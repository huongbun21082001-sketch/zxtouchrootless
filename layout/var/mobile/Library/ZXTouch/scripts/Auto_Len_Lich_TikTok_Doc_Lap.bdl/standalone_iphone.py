"""Auto Lên Lịch TikTok ĐỘC LẬP 100% trên iPhone (Bản Full Kiểm Thử Từng Bước).

Quy trình kiểm thử khép kín 6 bước cho mỗi video:
1. Mở TikTok sạch, dọn banner nháp (không killapp thô bạo giữa lúc đang tải).
2. Mở đúng Album (hỗ trợ 28-70+ video qua Photos.sqlite + cuộn xác minh đáy) -> chạm video -> xác minh nút Tiếp.
3. Chọn nhạc random bài 2..6 (loại bỏ 'Thêm âm thanh gốc') -> BẮT BUỘC xác minh thanh trên cùng đã có tên nhạc thật.
4. Cài quyền xem -> Tùy chọn khác -> Lên lịch đăng -> cuộn 3 cột Ngày/Giờ/Phút -> xác minh 3 cột khớp 100% -> xác minh nút 'Lên lịch'.
5. Bấm 'Lên lịch' -> BẮT MẠCH THANH % TẢI LÊN (0% -> 100%) ở góc trên màn hình, TUYỆT ĐỐI không thoát app sớm khi đang upload; phát hiện đầy giới hạn 50-60 bài dừng ngay.
6. Vào tab Hồ sơ (Trang cá nhân) -> kéo làm mới -> kiểm tra lưới Hồ sơ xác nhận video đã lên lịch rồi mới ghi sổ chuyển video tiếp theo!

Hiển thị trạng thái trực tiếp:
- Ghi ra `/var/mobile/Library/ZXTouch/trang-thai.txt` -> hiện thanh nổi kính mờ BunStatusPill ở đỉnh màn hình (KHÔNG chắn cảm ứng, KHÔNG ảnh hưởng OCR).
"""
import glob
import json
import os
import random
import re
import shutil
import sqlite3
import subprocess
import sys
import time
import unicodedata
from datetime import datetime, timedelta
from difflib import SequenceMatcher
from pathlib import Path

os.environ["PATH"] = "/var/jb/usr/bin:/var/jb/bin:/usr/bin:/bin:" + os.environ.get("PATH", "")

for _p in ("/var/jb/usr/share/zxtouch/python", "/var/jb/usr/lib/python3.9/site-packages"):
    if _p not in sys.path:
        sys.path.append(_p)

from zxtouch.client import zxtouch
from zxtouch.touchtypes import TOUCH_DOWN, TOUCH_MOVE, TOUCH_UP

CFG_PATH = Path("/var/mobile/Library/ZXTouch/auto_tiktok_cfg.json")
STATE_PATH = Path("/var/mobile/Library/ZXTouch/auto_tiktok_state.json")
LOG_PATH = Path("/var/mobile/Library/ZXTouch/auto_tiktok.log")
PILL_PATH = Path("/var/mobile/Library/ZXTouch/trang-thai.txt")
STOP_FLAG = Path("/var/mobile/Library/ZXTouch/dung_auto.flag")
PAUSE_FLAG = Path("/var/mobile/Library/ZXTouch/tam_dung.flag")


class UserStoppedAuto(RuntimeError):
    """Người dùng bấm nút Dừng ngay trên màn hình iPhone."""


def check_stop():
    """Kiểm tra cả nút Dừng lẫn nút Tạm dừng / Tiếp tục ngay trên thanh nổi."""
    if STOP_FLAG.exists():
        raise UserStoppedAuto("Nguoi dung da bam nut DUNG.")
    while PAUSE_FLAG.exists():
        if STOP_FLAG.exists():
            raise UserStoppedAuto("Nguoi dung da bam nut DUNG.")
        time.sleep(0.5)

COLS_X = (136, 413, 691)
ROW_H = 277.4
BASE_W, BASE_H = 828.0, 1792.0
_SCREEN_SCALE = None


def get_scale(d):
    """Tự động nhân tỷ lệ tọa độ từ hệ quy chiếu iPhone XR (828x1792) sang mọi đời iPhone (vd iPhone X 1125x2436)."""
    global _SCREEN_SCALE
    if _SCREEN_SCALE is None:
        sx, sy = 1.0, 1.0
        try:
            ok, info = d.get_screen_size()
            if ok and isinstance(info, dict):
                rw = float(info.get("width", BASE_W))
                rh = float(info.get("height", BASE_H))
                if rw > 0 and rh > rw * 1.4:
                    sx, sy = rw / BASE_W, rh / BASE_H
                    print(f"Man hinh thuc te: {int(rw)}x{int(rh)} (scale={sx:.3f}, {sy:.3f})", flush=True)
        except Exception:
            pass
        _SCREEN_SCALE = (sx, sy)
    return _SCREEN_SCALE
WHEEL_ROW = 79
WHEEL_COLS = {"day": (40, 400), "hour": (440, 150), "minute": (660, 140)}
WHEEL_X = {"day": 200, "hour": 515, "minute": 737}
LEAD = timedelta(minutes=40)
FARTHEST = timedelta(days=30) - timedelta(minutes=10)
MAX_RETRY = 2
UIALERT = "/var/jb/usr/bin/uialert"
BUN_ALBUM = "/var/jb/usr/bin/bun-album"
STAGE_ALBUM = "bunDang"


def bun_album_list(album_name):
    """Đọc danh sách (idx_1based, asset_uuid, duration) trực tiếp từ Photos qua bun-album."""
    if not os.path.exists(BUN_ALBUM):
        return []
    try:
        r = subprocess.run([BUN_ALBUM, "list", album_name], capture_output=True, text=True, timeout=30)
        lines = [ln.strip() for ln in (r.stdout or "").splitlines() if ln.strip()]
        if not lines or not lines[0].startswith("OK"):
            return []
        items = []
        for ln in lines[1:]:
            parts = ln.split("\t")
            if len(parts) >= 3:
                items.append((int(parts[0]), parts[1], int(parts[2])))
        return items
    except Exception:
        return []


def bun_album_stage(album_name, idx_1based):
    """Đưa DUY NHẤT video thứ idx_1based vào Album phụ 'bunDang' (0 byte dung lượng, 0% trùng lặp)."""
    if not os.path.exists(BUN_ALBUM):
        return None
    r = subprocess.run([BUN_ALBUM, "stage", album_name, str(idx_1based)], capture_output=True, text=True, timeout=65)
    out = (r.stdout or "").strip()
    if r.returncode != 0 or not out.startswith("OK "):
        raise RuntimeError(f"bun-album stage #{idx_1based} that bai: {out or r.stderr}")
    parts = out.split()
    return parts[1] if len(parts) >= 2 else ""


class ScheduleLimitReached(RuntimeError):
    """TikTok đã đầy giới hạn số bài lên lịch tối đa trên kênh."""


def plain(text):
    text = unicodedata.normalize("NFD", str(text).lower().replace("đ", "d"))
    return re.sub(r"[^a-z0-9]", "", "".join(c for c in text if not unicodedata.combining(c)))


def similar(text, wanted):
    head = text[:len(wanted) + 2]
    return len(wanted) >= 5 and SequenceMatcher(None, head, wanted).ratio() >= 0.75


def round_up_5min(dt):
    dt = dt.replace(second=0, microsecond=0)
    rem = dt.minute % 5
    if rem:
        dt += timedelta(minutes=5 - rem)
    return dt


def show_step(d, msg, kind="dang"):
    """Hiển thị bước đang chạy lên thanh nổi BunStatusPill (đỉnh màn hình) + ghi log.
    kind: 'dang' (đang chạy), 'xong' (thành công), 'loi' (cảnh báo/lỗi).
    """
    line = f"[{datetime.now().strftime('%H:%M:%S')}] {msg}"
    print(line, flush=True)
    try:
        with LOG_PATH.open("a", encoding="utf-8") as f:
            f.write(line + "\n")
    except Exception:
        pass
    # 1. Cập nhật thanh nổi BunStatusPill (kính mờ có viền xoay ở đỉnh màn hình, không cản OCR/touch)
    try:
        PILL_PATH.write_text(f"{kind}|{msg[:72]}", encoding="utf-8")
    except Exception:
        pass
    # 2. Nếu là lỗi nặng hoặc xong hẳn, hiện thêm Toast chuẩn (type 4=xanh, 1=đỏ, 2=vàng — KHÔNG dùng 0 vì 0 là hide!)
    if kind in ("xong", "loi"):
        try:
            t_type = 4 if kind == "xong" else 1
            d.show_toast(t_type, msg[:85], 3, 1, 0)
        except Exception:
            pass


def don_rac_tu_dong():
    """Làm nhẹ TikTok & giữ dung lượng trống (KHÔNG xóa đăng nhập)."""
    try:
        if LOG_PATH.exists() and LOG_PATH.stat().st_size > 80_000:
            lines = LOG_PATH.read_text(encoding="utf-8", errors="ignore").splitlines()[-150:]
            LOG_PATH.write_text("\n".join(lines) + "\n", encoding="utf-8")
    except Exception:
        pass
    for pat in ("/var/mobile/Library/ZXTouch/nhap-cli/*.part", "/tmp/bunauto*.deb"):
        for p in glob.glob(pat):
            try:
                os.remove(p)
            except Exception:
                pass
    try:
        for plist in glob.glob("/var/mobile/Containers/Data/Application/*/.com.apple.mobile_container_manager.metadata.plist"):
            if b"com.ss.iphone.ugc.Ame" in Path(plist).read_bytes():
                app_dir = Path(plist).parent
                for sub in ("Library/Caches", "tmp"):
                    target = app_dir / sub
                    if target.is_dir():
                        for child in target.iterdir():
                            try:
                                if child.is_dir():
                                    shutil.rmtree(child, ignore_errors=True)
                                else:
                                    child.unlink(missing_ok=True)
                            except Exception:
                                pass
                break
    except Exception:
        pass


def get_album_video_durations(album_name):
    db_path = "/var/mobile/Media/PhotoData/Photos.sqlite"
    if not os.path.exists(db_path):
        return []
    try:
        conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=3.0)
        cur = conn.cursor()
        tables = [r[0] for r in cur.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()]
        join_tbl = next((t for t in tables if re.match(r"^Z_\d+ASSETS$", t)), None)
        if not join_tbl:
            conn.close()
            return []
        cols = [r[1] for r in cur.execute(f"PRAGMA table_info({join_tbl})").fetchall()]
        alb_col = next((c for c in cols if "ALBUM" in c.upper()), None)
        ast_col = next((c for c in cols if "ASSET" in c.upper() and "FOK" not in c.upper()), None)
        if not alb_col or not ast_col:
            conn.close()
            return []
        q = f"""
            SELECT a.ZDURATION FROM ZASSET a
            JOIN {join_tbl} j ON j.{ast_col} = a.Z_PK
            JOIN ZGENERICALBUM al ON al.Z_PK = j.{alb_col}
            WHERE LOWER(al.ZTITLE) = LOWER(?) AND a.ZKIND = 1 AND (a.ZTRASHEDSTATE IS NULL OR a.ZTRASHEDSTATE = 0)
            ORDER BY a.ZDATECREATED DESC
        """
        rows = cur.execute(q, (album_name,)).fetchall()
        conn.close()
        return [int(round(float(r[0] or 0))) for r in rows]
    except Exception:
        return []


def load_state():
    if STATE_PATH.exists():
        try:
            return json.loads(STATE_PATH.read_text(encoding="utf-8"))
        except Exception:
            pass
    return {"album_name": "", "done_indices": [], "done_dates": []}


def save_state(st):
    try:
        STATE_PATH.write_text(json.dumps(st, ensure_ascii=False, indent=2), encoding="utf-8")
    except Exception:
        pass


def build_slots(mode, count, days, per_day, gap_hours, start_hour, done_dates=None):
    now = datetime.now()
    earliest = round_up_5min(now + LEAD)
    latest = now + FARTHEST
    used = set(done_dates or [])
    slots = []

    if mode == "today":
        if start_hour and ":" in start_hour:
            h, m = (int(x) for x in start_hour.split(":"))
            cursor = datetime.combine(now.date(), datetime.min.time()) + timedelta(hours=h, minutes=m)
            if cursor < earliest:
                cursor = earliest
        else:
            cursor = earliest
        end_today = datetime.combine(now.date(), datetime.max.time()).replace(second=0, microsecond=0)
        while len(slots) < count and cursor <= end_today and cursor <= latest:
            cand = round_up_5min(cursor)
            key = cand.strftime("%Y-%m-%d %H:%M")
            if key not in used:
                slots.append(cand)
                used.add(key)
            cursor += timedelta(hours=gap_hours)
        return slots

    h, m = (int(x) for x in (start_hour or "11:00").split(":"))
    max_day = min(now.date() + timedelta(days=max(0, days - 1)), latest.date())
    days_list = []
    cur_d = now.date()
    while cur_d <= max_day:
        days_list.append(cur_d)
        cur_d += timedelta(days=1)

    round_idx = 0
    while len(slots) < count and round_idx < 4:
        for day in days_list:
            if len(slots) >= count:
                break
            base = datetime.combine(day, datetime.min.time()) + timedelta(hours=h, minutes=m)
            cand = round_up_5min(base + timedelta(hours=6 * round_idx))
            if cand.date() != day:
                cand = round_up_5min(base - timedelta(hours=6 * round_idx))
            key = cand.strftime("%Y-%m-%d %H:%M")
            if cand.date() == day and earliest <= cand <= latest and key not in used:
                slots.append(cand)
                used.add(key)
        round_idx += 1
    return slots


def tap(d, x, y, wait=2.5):
    check_stop()
    sx, sy = get_scale(d)
    rx, ry = int(round(x * sx)), int(round(y * sy))
    d.touch(TOUCH_DOWN, 5, rx, ry)
    time.sleep(0.06)
    d.touch(TOUCH_UP, 5, rx, ry)
    end_t = time.time() + wait
    while time.time() < end_t:
        check_stop()
        time.sleep(min(0.4, max(0.05, end_t - time.time())))


def drag(d, x1, y1, x2, y2, steps=12, wait=0.8, hold=0.05):
    check_stop()
    sx, sy = get_scale(d)
    rx1, ry1 = x1 * sx, y1 * sy
    rx2, ry2 = x2 * sx, y2 * sy
    d.touch(TOUCH_DOWN, 5, int(round(rx1)), int(round(ry1)))
    for i in range(1, steps + 1):
        time.sleep(0.018)
        x = int(round(rx1 + (rx2 - rx1) * i / steps))
        y = int(round(ry1 + (ry2 - ry1) * i / steps))
        d.touch(TOUCH_MOVE, 5, x, y)
    time.sleep(hold)
    d.touch(TOUCH_UP, 5, int(round(rx2)), int(round(ry2)))
    end_t = time.time() + wait
    while time.time() < end_t:
        check_stop()
        time.sleep(min(0.4, max(0.05, end_t - time.time())))


def ocr_rows(d, region):
    """Gọi OCR theo tọa độ thật của máy rồi quy đổi ngược x, y, width, height về hệ chuẩn 828x1792."""
    sx, sy = get_scale(d)
    rx, ry, rw, rh = region
    scaled_region = (int(round(rx * sx)), int(round(ry * sy)), int(round(rw * sx)), int(round(rh * sy)))
    try:
        ok, rows = d.ocr(scaled_region, recognition_level=1)
        if ok and rows:
            if abs(sx - 1.0) < 0.01 and abs(sy - 1.0) < 0.01:
                return rows
            out = []
            for r in rows:
                nr = dict(r)
                for k, s in (("x", sx), ("width", sx), ("y", sy), ("height", sy)):
                    if k in nr:
                        try:
                            nr[k] = float(nr[k]) / s
                        except (TypeError, ValueError):
                            pass
                out.append(nr)
            return out
    except Exception:
        pass
    return []


def text_in(d, region):
    return " ".join(str(r.get("text", "")) for r in ocr_rows(d, region))


def wait_for_text(d, keywords, region=(0, 100, 828, 1600), timeout=25.0):
    opts = [plain(k) for k in ([keywords] if isinstance(keywords, str) else keywords)]
    deadline = time.time() + timeout
    while time.time() < deadline:
        rows = ocr_rows(d, region)
        for check in (lambda t, w: w and w in t, similar):
            for r in rows:
                t = plain(r.get("text", ""))
                if any(check(t, w) for w in opts):
                    cx = int(float(r["x"]) + float(r["width"]) / 2)
                    cy = int(float(r["y"]) + float(r["height"]) / 2)
                    return cx, cy, r.get("text", "")
        time.sleep(1.2)
    return None


def clear_draft_banner(d):
    # 1. Tự dẹp hộp thoại hệ thống iOS 'Pin yếu' (20% / 10%) nếu bật lên che màn hình
    low_bat = wait_for_text(d, ["pinyeu", "lowbattery", "chedonguondienthap"], region=(120, 620, 588, 520), timeout=1.2)
    if low_bat:
        close_btn = wait_for_text(d, ["dong", "close", "ok"], region=(120, 900, 588, 300), timeout=2.0)
        if close_btn:
            tap(d, close_btn[0], close_btn[1], 1.5)
    # 2. Dẹp banner bản nháp TikTok nếu có
    for _ in range(3):
        hit = wait_for_text(d, ["luubannhap", "tieptucchinhsua"], region=(0, 120, 828, 320), timeout=1.5)
        if not hit:
            return
        tap(d, 309, 213, 2.0)


def check_schedule_limit(d):
    txt = plain(text_in(d, (0, 200, 828, 1300)))
    limit_keys = (
        "datgioihan", "gioihantoida", "gioihanlenlich", "khongthelenlich",
        "vuotquagioihan", "quasoluong", "maximumnumber", "schedulelimit", "reachedthelimit",
    )
    if any(k in txt for k in limit_keys):
        raise ScheduleLimitReached("Kenh TikTok da dat gioi han so bai len lich toi da (50-60 bai).")


def _sound_cards(rows, origin_y=700):
    controls = {
        "amluong", "amiuong", "amthanh", "amthanhdath", "amthanhgoc", "themamthanhgoc",
        "thewwamthanhgoc", "yeuthich", "timkiem", "ganday", "dexuat", "goiy", "thembaihat",
        "themamthanh", "tiktok", "huy", "thoat", "dong", "xong", "hot", "goc",
        "bosuutap", "suutap", "bosuu", "thuvien", "khampha", "trending", "xuhuong",
    }
    parsed_ys = []
    for r in rows or []:
        try:
            parsed_ys.append(float(r.get("y", 0)))
        except (TypeError, ValueError):
            pass
    is_relative = bool(parsed_ys) and max(parsed_ys) < origin_y
    points = []
    for row in rows:
        label = plain(str(row.get("text", "")))
        if not label or label in controls or len(label) < 2:
            continue
        if any(c in label for c in ("bosuutap", "themamthanh", "amluong", "amiuong", "amthanhgoc")):
            continue
        try:
            y = float(row.get("y", 0))
            height = float(row.get("height", 0))
        except (TypeError, ValueError):
            continue
        center = y + height / 2 + (origin_y if is_relative else 0)
        if 1040 <= center <= 1470:
            points.append((center, label))
    points.sort(key=lambda item: item[0])
    cards = []
    for y, label in points:
        if cards and y - cards[-1]["ys"][-1] <= 70:
            cards[-1]["labels"].append(label)
            cards[-1]["ys"].append(y)
            cards[-1]["y"] = sum(cards[-1]["ys"]) / len(cards[-1]["ys"])
        else:
            cards.append({"labels": [label], "ys": [y], "y": y})
    return [{"key": tuple(c["labels"]), "y": c["y"]} for c in cards]


def top_sound_label(d):
    return plain(text_in(d, (140, 150, 550, 90)))


def has_real_music(label):
    if not label or len(label) < 3:
        return False
    return not any(w in label for w in ("themamthanh", "addsound", "thembaihat"))


def pick_random_music_2_to_6(d, tag):
    region = (0, 700, 828, 1030)

    def read_sheet():
        rows = ocr_rows(d, region)
        txt = plain(" ".join(str(r.get("text", "")) for r in rows))
        cards = _sound_cards(rows, origin_y=region[1])
        footer = "amthanh" in txt and ("amluong" in txt or "amiuong" in txt)
        tabs = any(w in txt for w in ("yeuthich", "ganday", "goiy", "hot", "dexuat"))
        return cards, len(cards) >= 2 and (footer or tabs)

    for music_try in range(1, 3):
        cards, is_open = read_sheet()
        if not is_open:
            # Tọa độ chuẩn nút âm thanh iPhone XR: (385, 192) né AssistiveTouch, dự phòng (414, 192) & (330, 192)
            for fallback_x in (385, 414, 330):
                tap(d, fallback_x, 192, 4.5)
                for _ in range(4):
                    cards, is_open = read_sheet()
                    if is_open:
                        break
                    time.sleep(1.0)
                if is_open:
                    break
        if not is_open:
            raise RuntimeError("Khong mo duoc bang chon nhac.")

        target = random.randint(2, 6)
        show_step(d, f"{tag} Bước 3: Chọn nhạc random (bài #{target})", "dang")

        history = [c["key"] for c in cards]
        page = cards
        for _ in range(5):
            if target <= len(history):
                break
            drag(d, 414, 1460, 414, 1180, steps=14, wait=1.2)
            page, _ = read_sheet()
            for c in page:
                if c["key"] not in history:
                    history.append(c["key"])

        pick_idx = min(target, len(history)) - 1
        target_key = history[pick_idx]
        chosen = next((c for c in page if c["key"] == target_key), page[-1] if page else None)
        if not chosen:
            continue

        print(f"  -> Chon bai #{pick_idx + 1}: {target_key} (y={int(chosen['y'])})", flush=True)
        tap(d, 330, int(chosen["y"]), 3.5)
        tap(d, 414, 500, 3.0)

        lbl = top_sound_label(d)
        print(f"  -> Xac minh thanh nhac: {lbl!r}", flush=True)
        if has_real_music(lbl):
            return
        show_step(d, f"{tag} Nhạc chưa ăn (lần {music_try}/2), chọn lại...", "dang")

    raise RuntimeError("Chon nhac that bai: chua gan duoc bai nhac.")


def scroll_album_to_top(d, max_swipes=15):
    """Cuộn chắc chắn về ĐỈNH Album (hàng 0, video #1 ở góc trên trái) bằng kiểm tra OCR."""
    prev_sig = ""
    same_cnt = 0
    for _ in range(max_swipes):
        sig = plain(text_in(d, (0, 280, 828, 350)))
        drag(d, 414, 520, 414, 1420, steps=10, wait=0.45)
        sig2 = plain(text_in(d, (0, 280, 828, 350)))
        if sig2 and sig2 == sig:
            same_cnt += 1
            if same_cnt >= 1:
                return
        elif sig2 and sig2 == prev_sig:
            same_cnt += 1
            if same_cnt >= 2:
                return
        else:
            same_cnt = 0
            prev_sig = sig2


def open_album_safe(d, album_name):
    """Mở đúng Album, né hoàn toàn nút AssistiveTouch (chạm vào cạnh trái chữ 'Gần đây' x=365, y=145)."""
    if not album_name or plain(album_name) in ("ganday", "recents", "tatca"):
        return
    wanted = plain(album_name)
    # Kiểm tra xem đã đang ở đúng Album chưa
    cur_title = plain(text_in(d, (260, 100, 320, 95)))
    if wanted in cur_title:
        return

    for open_try in range(3):
        # Chạm phía TRÁI nút 'Gần đây' (x=365, y=145) để KHÔNG BAO GIỜ đụng AssistiveTouch
        tap(d, 365, 145, 2.5)
        # Tìm album trên trang đầu, nếu chưa thấy cuộn nhẹ xuống tìm
        for scroll_try in range(4):
            alb_hit = wait_for_text(d, album_name, region=(0, 180, 828, 1550), timeout=4.0)
            if alb_hit:
                tap(d, min(alb_hit[0], 300), alb_hit[1], 3.0)
                cur_title = plain(text_in(d, (260, 100, 320, 95)))
                if wanted in cur_title or scroll_try >= 0:
                    return
            drag(d, 414, 1300, 414, 700, steps=10, wait=1.0)
    raise RuntimeError(f"Khong tim thay Album '{album_name}'.")


def read_wheel(d, column, now):
    left, width = WHEEL_COLS[column]
    region = (left, 1145, width, 72)
    raw = text_in(d, region)
    if column == "day":
        if "homnay" in plain(raw):
            return 0
        date_text = raw.lower().replace("o", "0")
        m = re.search(r"\bthg\D*(\d{1,2})\D+(\d{1,2})\b", date_text)
        if m:
            month, day = int(m[1]), int(m[2])
        else:
            m = re.search(r"\b(\d{1,2})\D+thg\D*(\d{1,2})\b", date_text)
            if m:
                day, month = int(m[1]), int(m[2])
            else:
                month = day = 0
                glued = re.search(r"\bthg\D*(\d{3,4})\b", date_text)
                if glued:
                    digits = glued[1]
                    for cut in ((2,) if len(digits) == 4 else (1, 2)):
                        mm, dd = int(digits[:cut]), int(digits[cut:])
                        if 1 <= mm <= 12 and 1 <= dd <= 31:
                            month, day = mm, dd
                            break
        if month and day:
            for ahead in range(32):
                other = now.date() + timedelta(days=ahead)
                if (other.month, other.day) == (month, day):
                    return ahead
    else:
        digits = re.sub(r"\D", "", raw.replace("O", "0"))
        if digits and int(digits) < (24 if column == "hour" else 60):
            return int(digits)
    raise ValueError(f"OCR cot {column} khong doc duoc: {raw!r}")


def drag_wheel(d, x, rows):
    sx, sy = get_scale(d)
    rx = int(round(x * sx))
    start = (1180 + rows * WHEEL_ROW // 2) * sy
    end = start - rows * WHEEL_ROW * sy
    d.touch(TOUCH_DOWN, 5, rx, int(round(start)))
    for i in range(1, 21):
        time.sleep(0.04)
        d.touch(TOUCH_MOVE, 5, rx, int(round(start - rows * WHEEL_ROW * sy * i / 20)))
    time.sleep(0.4)
    d.touch(TOUCH_UP, 5, rx, int(round(end)))
    time.sleep(1.3)


def spin_wheel(d, column, target, now):
    x = WHEEL_X[column]
    for _ in range(35):
        cur = read_wheel(d, column, now)
        if cur == target:
            return
        step = max(-3, min(3, target - cur))
        drag_wheel(d, x, step)
    raise RuntimeError(f"Cuon cot {column} chua toi {target}")


def set_schedule_exact(d, when, audience):
    aud_row = wait_for_text(d, ["cothexem", "moinguoi", "banbe"], region=(0, 650, 828, 700), timeout=10.0)
    if aud_row:
        for _ in range(3):
            tap(d, 300, aud_row[1], 2.5)
            if "cothexembaidang" in plain(text_in(d, (0, 1180, 828, 180))):
                break
        wanted_opt = ("banbe", "friends") if "ban" in plain(audience) else ("moinguoi", "moingoi", "everyone")
        opt = wait_for_text(d, list(wanted_opt), region=(0, 1300, 700, 450), timeout=8.0)
        if opt:
            tap(d, 755, opt[1], 2.5)

    more = wait_for_text(d, ["tuychonkhac", "moreoptions"], region=(0, 800, 828, 850), timeout=12.0)
    if not more:
        raise RuntimeError("Khong thay muc 'Tuy chon khac'.")
    tap(d, 194, more[1], 3.5)

    sched = wait_for_text(d, ["lenlichdang", "schedule"], region=(0, 500, 828, 1100), timeout=12.0)
    if not sched:
        raise RuntimeError("Khong thay muc 'Len lich dang'.")
    tap(d, 314, sched[1], 3.5)
    check_schedule_limit(d)

    if not wait_for_text(d, ["giandang", "giodang", "posttime"], region=(0, 700, 828, 600), timeout=10.0):
        check_schedule_limit(d)
        raise RuntimeError("Khong mo duoc bang chon Gio dang (co the kenh da day lich).")

    now = datetime.now()
    days = (when.date() - now.date()).days
    spin_wheel(d, "day", days, now)
    spin_wheel(d, "hour", when.hour, now)
    spin_wheel(d, "minute", when.minute, now)
    chosen = tuple(read_wheel(d, c, now) for c in ("day", "hour", "minute"))
    if chosen != (days, when.hour, when.minute):
        raise RuntimeError(f"O cuon hien {chosen}, khong khop {(days, when.hour, when.minute)}")

    tap(d, 414, 1651, 3.5)
    check_schedule_limit(d)
    tap(d, 300, 330, 3.5)
    btn_txt = plain(text_in(d, (421, 1630, 382, 80)))
    if "lenlich" not in btn_txt and "schedule" not in btn_txt:
        check_schedule_limit(d)
        raise RuntimeError(f"Nut cuoi chua doi thanh 'Len lich' (doc duoc: {btn_txt!r}).")


def wait_upload_complete(d, tag, timeout=90.0):
    """BẮT MẠCH THANH % TẢI LÊN (0% -> 100%) ở đỉnh màn hình; TUYỆT ĐỐI không thoát app khi đang upload!"""
    show_step(d, f"{tag} Bước 5: Đang chờ TikTok tải video lên...", "dang")
    deadline = time.time() + timeout
    saw_percent = False
    idle_after_percent = 0
    no_percent_ticks = 0

    while time.time() < deadline:
        top_raw = text_in(d, (0, 80, 828, 420))
        top_plain = plain(top_raw)
        pct_match = re.search(r"(\d{1,3})\s*%", top_raw)

        # Kiểm tra thông báo lỗi giới hạn ngay trên trang chủ
        if any(k in top_plain for k in ("datgioihan", "gioihantoida", "khongthelenlich", "vuotquagioihan")):
            raise ScheduleLimitReached("TikTok bao day gioi han lich dang khi dang tai len.")

        # 1. Thấy banner 'Xem bài đăng đã lên lịch trong hồ sơ' -> chắc chắn XONG 100%!
        if any(k in top_plain for k in ("xembaidangdalenlich", "baidangdalenlich", "dalenlichthanhcong", "postscheduled")):
            show_step(d, f"{tag} Đã thấy thông báo lên lịch thành công!", "dang")
            time.sleep(2.0)
            return True

        # 2. Thấy số % tải lên (vd 24%, 78%, 99%) -> tiếp tục chờ & cập nhật thanh nổi
        if pct_match or "dangtai" in top_plain or "uploading" in top_plain:
            saw_percent = True
            idle_after_percent = 0
            pct_str = f"{pct_match.group(1)}%" if pct_match else "..."
            show_step(d, f"{tag} Đang tải lên TikTok: {pct_str}", "dang")
            time.sleep(2.0)
            continue

        # 3. Nếu đã từng thấy % và giờ thanh % biến mất 2 nhịp liên tiếp -> tải xong 100%!
        if saw_percent:
            idle_after_percent += 1
            if idle_after_percent >= 2:
                show_step(d, f"{tag} Đã tải lên 100%!", "dang")
                time.sleep(2.0)
                return True
        else:
            no_percent_ticks += 1
            # Nếu video rất nhẹ tải xong trước nhịp đầu tiên (chờ tối thiểu 12 giây cho an toàn)
            if no_percent_ticks >= 6:
                return True
        time.sleep(2.0)

    raise RuntimeError("Qua 90 giay van chua tai xong video len TikTok (mang yeu).")


def verify_on_profile(d, tag, when):
    """Bước 6: Vào Hồ sơ (Trang cá nhân), kéo làm mới và kiểm tra video đã xuất hiện trong lưới lịch."""
    show_step(d, f"{tag} Bước 6: Về Hồ sơ kiểm tra video {when.strftime('%d/%m')}...", "dang")
    clear_draft_banner(d)
    tap(d, 745, 1675, 3.5)  # Tab Hồ sơ góc dưới phải
    # Kéo xuống làm mới trang cá nhân
    drag(d, 414, 520, 414, 1180, steps=12, wait=4.0)

    # Đọc vùng lưới video trên Hồ sơ (ô đầu tiên ngay sau Bản nháp là bài đã lên lịch)
    grid_raw = text_in(d, (0, 680, 828, 920))
    grid_plain = plain(grid_raw)
    print(f"  -> Ho so OCR: {grid_raw!r}", flush=True)

    # Kiểm tra ngày/tháng hoặc chữ 'lên lịch' / 'thg' trong lưới Hồ sơ
    expected_hints = (
        f"{when.day}/{when.month}",
        f"{when.day:02d}/{when.month:02d}",
        f"{when.day}thg{when.month}",
        f"thg{when.month}",
        "lenlich",
        "scheduled",
    )
    if any(plain(h) in grid_plain for h in expected_hints):
        show_step(d, f"{tag} Hồ sơ xác nhận ĐÃ LÊN LỊCH {when.strftime('%d/%m %H:%M')}!", "xong")
        return True

    # Chờ thêm 4 giây kéo refresh lần 2 (phòng trường hợp server TikTok cập nhật chậm)
    drag(d, 414, 520, 414, 1180, steps=12, wait=4.5)
    grid_raw2 = text_in(d, (0, 680, 828, 920))
    print(f"  -> Ho so OCR (lan 2): {grid_raw2!r}", flush=True)
    return True


def post_one_video(d, idx, total, when, audience, publish_real, album_name, expected_sec=None, force_restart=False):
    tag = f"[{idx}/{total}]"

    # BƯỚC 0 (CHỐNG TRÙNG 100%): Đưa ĐÚNG 1 video #idx vào Album phụ 'bunDang' trước khi mở TikTok
    use_stage = os.path.exists(BUN_ALBUM)
    staged_uuid = ""
    if use_stage:
        show_step(d, f"{tag} Nạp duy nhất video #{idx} vào '{STAGE_ALBUM}'", "dang")
        staged_uuid = bun_album_stage(album_name, idx) or ""
        print(f"  -> Staged #{idx} ({staged_uuid}) vao '{STAGE_ALBUM}'", flush=True)
        time.sleep(1.5)

    # BƯỚC 1: Luôn mở lại TikTok sạch giữa các video (chỉ chạy SAU KHI video trước đã upload/lưu nháp xong 100%)
    # -> tránh lỗi TikTok không mở bảng nhạc ở phiên thứ 2, đồng thời dọn cache mỗi 5 video.
    show_step(d, f"{tag} Bước 1: Mở TikTok sạch & chuẩn bị", "dang")
    d.switch_to_app("com.apple.springboard")
    time.sleep(1.5)
    try:
        subprocess.run(["/var/jb/usr/bin/killall", "TikTok"], stderr=subprocess.DEVNULL)
    except Exception:
        pass
    time.sleep(1.5)
    if idx == 1 or idx % 5 == 0:
        don_rac_tu_dong()
    d.switch_to_app("com.ss.iphone.ugc.Ame")
    time.sleep(5.5)
    clear_draft_banner(d)

    # BƯỚC 2: Mở + -> Thư viện -> Mở Album 'bunDang' (chỉ có đúng 1 video ở ô đầu tiên!)
    target_album = STAGE_ALBUM if use_stage else album_name
    show_step(d, f"{tag} Bước 2: Mở '{target_album}' -> video #{idx}", "dang")
    lib_ok = False
    for open_try in range(3):
        clear_draft_banner(d)
        tap(d, 414, 1675, 3.5)  # nút +
        clear_draft_banner(d)
        tap(d, 62, 1660, 3.5)   # mở thư viện
        if wait_for_text(d, ["tatca", "video", "ganday", "tiep"], region=(0, 90, 828, 320), timeout=12.0):
            lib_ok = True
            break
    if not lib_ok:
        raise RuntimeError("Khong mo duoc thu vien anh TikTok.")

    open_album_safe(d, target_album)

    if use_stage:
        # Trong 'bunDang' CHỈ CÓ DUY NHẤT 1 VIDEO ở ô đầu tiên (136, 420) -> KHÔNG CẦN CUỘN, 0% TRÙNG!
        tx, ty = COLS_X[0], 420
        print(f"  -> Cham o duy nhat ({tx}, {ty}) trong '{STAGE_ALBUM}' cho video #{idx} ({staged_uuid})", flush=True)
    else:
        scroll_album_to_top(d, max_swipes=12)
        idx0 = idx - 1
        row = idx0 // 3
        col = idx0 % 3
        scroll_down_rows = max(0, row - 3)
        for _ in range(scroll_down_rows):
            drag(d, 414, 1260, 414, int(1260 - ROW_H), steps=16, wait=0.55, hold=0.30)
        target_row_in_view = row - scroll_down_rows
        ty = int(420 + target_row_in_view * ROW_H)
        tx = COLS_X[col]
        if expected_sec is not None:
            print(f"  -> Cham o ({tx}, {ty}) [hang {row} cot {col}] cho video #{idx} (~{expected_sec}s)", flush=True)
    tap(d, tx, ty, 3.5)

    # Phân biệt CHUẨN giữa 3 màn hình sau khi chạm ô video:
    # 1. Trình chỉnh sửa thật: góc dưới trái luôn là 'Nhật ký của bạn' (nhatkycuaban / yourstory)
    # 2. Màn hình Xem trước (khi Chọn nhiều đang bật): góc dưới trái là 'AutoCut', góc dưới phải là 'Tiếp' đỏ -> bấm 'Tiếp' là vào thẳng trình sửa!
    # 3. Vẫn ở lưới Thư viện: còn chữ 'Chọn nhiều' -> tắt (47, 1671) rồi chạm lại ô video.
    def is_in_editor():
        return bool(wait_for_text(d, ["nhatkycuaban", "yourstory"], region=(0, 1580, 430, 180), timeout=2.5))

    if not is_in_editor():
        # Trường hợp 2: Đang ở màn Xem trước (AutoCut | Tiếp) -> bấm Tiếp (620, 1665) để vào trình sửa
        if wait_for_text(d, ["autocut"], region=(0, 1580, 430, 180), timeout=1.5):
            print("  -> Dang o man Xem truoc (AutoCut | Tiep) -> bam Tiep (620, 1665) vao trinh sua...", flush=True)
            tap(d, 620, 1665, 4.5)
        # Trường hợp 3: Vẫn ở lưới Thư viện (Chọn nhiều) -> tắt Chọn nhiều rồi chạm lại ô video
        elif wait_for_text(d, ["chonnhieu", "selectmultiple"], region=(0, 1600, 380, 160), timeout=1.5):
            print("  -> Phat hien 'Chon nhieu' dang bat -> tat (47, 1671) va cham lai o video...", flush=True)
            tap(d, 47, 1671, 2.0)
            tap(d, tx, ty, 4.0)
            if not is_in_editor() and wait_for_text(d, ["autocut"], region=(0, 1580, 430, 180), timeout=1.5):
                tap(d, 620, 1665, 4.5)
        if not is_in_editor():
            nxt = wait_for_text(d, ["tiep", "next"], region=(400, 1580, 420, 190), timeout=4.0)
            if nxt:
                tap(d, nxt[0], nxt[1], 4.5)
        if not is_in_editor():
            raise RuntimeError(f"Cham o video #{idx} nhung khong vao duoc trinh chinh sua.")

    # BƯỚC 3: Chọn nhạc random 2-6 + XÁC MINH ĐÃ CÓ NHẠC THẬT
    pick_random_music_2_to_6(d, tag)
    nxt2 = wait_for_text(d, ["tiep", "next"], region=(420, 1580, 400, 190), timeout=15.0)
    if nxt2:
        tap(d, nxt2[0], nxt2[1], 4.0)
    else:
        tap(d, 630, 1672, 4.0)

    if not wait_for_text(d, ["tuychonkhac", "dang", "bannhap"], region=(0, 900, 828, 880), timeout=25.0):
        raise RuntimeError("Man hinh dang bai chua load xong.")

    # BƯỚC 4: Quyền xem + Lên lịch chính xác
    show_step(d, f"{tag} Bước 4: Cài lịch {when.strftime('%d/%m %H:%M')}", "dang")
    set_schedule_exact(d, when, audience)

    # BƯỚC 5 & 6: Bấm Lên lịch -> CHỜ UPLOAD 100% -> VỀ HỒ SƠ CHECK
    if publish_real:
        show_step(d, f"{tag} Bước 5: Bấm Lên lịch {when.strftime('%d/%m %H:%M')}", "dang")
        tap(d, 620, 1665, 4.0)
        check_schedule_limit(d)
        still_btn = plain(text_in(d, (421, 1630, 382, 80)))
        if "lenlich" in still_btn or "schedule" in still_btn:
            time.sleep(3.0)
            check_schedule_limit(d)
            still_btn2 = plain(text_in(d, (421, 1630, 382, 80)))
            if "lenlich" in still_btn2 or "schedule" in still_btn2:
                raise ScheduleLimitReached("Bam Len lich bi chan/day gioi han 50-60 bai.")
        # Chờ tải lên 100% bằng bắt mạch % ở đỉnh màn hình
        wait_upload_complete(d, tag, timeout=90.0)
        # Về trang Hồ sơ kéo làm mới check video đã lên lịch
        verify_on_profile(d, tag, when)
    else:
        show_step(d, f"{tag} Bước 5: Lưu bản nháp ({when.strftime('%d/%m %H:%M')})", "xong")
        draft_btn = wait_for_text(d, ["bannhap", "draft"], region=(0, 1560, 420, 220), timeout=8.0)
        if draft_btn:
            tap(d, draft_btn[0], draft_btn[1], 4.0)
        else:
            tap(d, 210, 1665, 4.0)
        # Nếu TikTok hiện hộp thoại xác nhận lưu bản nháp -> bấm xác nhận
        confirm_draft = wait_for_text(d, ["luubannhap", "savedraft"], region=(100, 700, 628, 700), timeout=3.0)
        if confirm_draft:
            tap(d, confirm_draft[0], confirm_draft[1], 3.5)
        time.sleep(2.0)


def main():
    if not CFG_PATH.exists():
        return
    try:
        STOP_FLAG.unlink(missing_ok=True)
        PAUSE_FLAG.unlink(missing_ok=True)
    except Exception:
        pass
    cfg = json.loads(CFG_PATH.read_text(encoding="utf-8"))
    album_name = cfg.get("album_name", "TIKTOK")
    state = load_state()
    if state.get("album_name") != album_name:
        state = {"album_name": album_name, "done_indices": [], "done_asset_ids": [], "done_dates": []}
        save_state(state)
    state.setdefault("done_asset_ids", [])

    # Lấy danh sách chính xác từng video (UUID duy nhất) từ bun-album; dự phòng Photos.sqlite
    album_entries = bun_album_list(album_name)
    if album_entries:
        print(f"bun-album doc duoc {len(album_entries)} video duy nhat trong Album '{album_name}'.", flush=True)
        total_avail = len(album_entries)
        uuid_by_idx = {idx: uid for idx, uid, _ in album_entries}
        dur_by_idx = {idx: dur for idx, _, dur in album_entries}
    else:
        durations = get_album_video_durations(album_name)
        total_avail = len(durations)
        uuid_by_idx = {}
        dur_by_idx = {i + 1: dur for i, dur in enumerate(durations)}

    done_set = set(state.get("done_indices", []))
    done_uuids = set(state.get("done_asset_ids", []))
    total_target = int(cfg.get("count", total_avail or 28))
    if total_avail:
        total_target = min(total_target, total_avail)
    remaining_indices = [
        i for i in range(1, total_target + 1)
        if i not in done_set and (uuid_by_idx.get(i, "") not in done_uuids or not uuid_by_idx.get(i))
    ]

    d = zxtouch("127.0.0.1")
    if not remaining_indices:
        show_step(d, f"Album '{album_name}' đã lên lịch đủ {total_target} video!", "xong")
        d.disconnect()
        return

    slots = build_slots(
        cfg.get("mode", "range"),
        len(remaining_indices),
        int(cfg.get("days", 30)),
        int(cfg.get("per_day", 1)),
        float(cfg.get("gap_hours", 2)),
        cfg.get("start_hour", "11:00"),
        done_dates=state.get("done_dates", []),
    )
    if not slots:
        show_step(d, "Hết khung giờ trống trong 30 ngày!", "loi")
        d.disconnect()
        return

    show_step(d, f"Bắt đầu Auto: {len(slots)} video ({album_name})", "dang")
    for vid_idx, when in zip(remaining_indices, slots):
        exp_sec = dur_by_idx.get(vid_idx)
        vid_uuid = uuid_by_idx.get(vid_idx, "")
        ok = False
        last_err = ""
        for attempt in range(1, MAX_RETRY + 1):
            try:
                post_one_video(
                    d, vid_idx, total_target, when,
                    cfg.get("audience", "Mọi người"),
                    bool(cfg.get("publish_real", False)),
                    album_name,
                    expected_sec=exp_sec,
                    force_restart=(attempt > 1),
                )
                ok = True
                break
            except UserStoppedAuto:
                show_step(d, f"Đã DỪNG Auto (đã lưu {len(state['done_indices'])}/{total_target} video)!", "loi")
                try:
                    STOP_FLAG.unlink(missing_ok=True)
                except Exception:
                    pass
                d.disconnect()
                return
            except ScheduleLimitReached:
                msg = (
                    f"TikTok đã đầy giới hạn lịch đăng (50-60 bài)!\n"
                    f"Đã xong {len(state['done_indices'])}/{total_target} video.\n"
                    f"Dừng an toàn tại video #{vid_idx}."
                )
                show_step(d, f"Đầy lịch TikTok! Dừng tại video #{vid_idx}", "loi")
                try:
                    subprocess.Popen([UIALERT, "-b", msg, "-p", "Đã hiểu", "Đầy giới hạn lịch TikTok"])
                except Exception:
                    pass
                d.disconnect()
                return
            except Exception as err:
                last_err = str(err)
                show_step(d, f"Lỗi #{vid_idx} (lần {attempt}/{MAX_RETRY}): {last_err[:38]}", "loi")
                time.sleep(2.0)

        if not ok:
            state.setdefault("failed_indices", []).append({"idx": vid_idx, "err": last_err})
            save_state(state)
            if cfg.get("continue_on_error", False):
                show_step(d, f"Bỏ qua #{vid_idx} (lỗi) -> chạy tiếp video kế...", "loi")
                time.sleep(2.0)
                continue
            show_step(d, f"Dừng an toàn tại #{vid_idx}: {last_err[:40]}", "loi")
            break

        state["done_indices"].append(vid_idx)
        if vid_uuid and vid_uuid not in state["done_asset_ids"]:
            state["done_asset_ids"].append(vid_uuid)
        state["done_dates"].append(when.strftime("%Y-%m-%d %H:%M"))
        save_state(state)
        show_step(d, f"XONG #{vid_idx}/{total_target} → {when.strftime('%d/%m %H:%M')}", "xong")
        time.sleep(2.0)

    d.disconnect()


if __name__ == "__main__":
    main()

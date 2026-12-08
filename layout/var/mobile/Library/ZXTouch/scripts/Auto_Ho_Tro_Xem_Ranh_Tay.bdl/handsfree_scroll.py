"""Chế độ Hỗ trợ xem rảnh tay (Hands-free Auto Scroll) cho người khuyết tật / xem không chạm tay.

Tính năng:
- Đọc cấu hình từ bong bóng nổi `bun` (/var/mobile/Library/ZXTouch/handsfree_cfg.json).
- Tự mở ứng dụng đã chọn (TikTok / YouTube / Facebook / giữ ứng dụng đang mở).
- Tự vuốt chuyển sang video kế tiếp sau khi hết thời lượng xem đã cài đặt.
- Hỗ trợ nút Tạm dừng / Tiếp tục (tam_dung.flag) và Dừng hẳn (dung_auto.flag) ngay trên thanh nổi BunStatusPill.
- Hết thời gian hẹn giờ tự về màn hình chính và khóa màn hình nghỉ ngơi (bun-nguon khoa).
- Tự động quy đổi tỷ lệ màn hình (get_scale) chuẩn cho mọi dòng máy iPhone (8 Plus, X, XR, Pro Max...).
"""
import json
import os
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

os.environ["PATH"] = "/var/jb/usr/bin:/var/jb/bin:/usr/bin:/bin:" + os.environ.get("PATH", "")

for _p in ("/var/jb/usr/share/zxtouch/python", "/var/jb/usr/lib/python3.9/site-packages"):
    if _p not in sys.path:
        sys.path.append(_p)

from zxtouch.client import zxtouch
from zxtouch.touchtypes import TOUCH_DOWN, TOUCH_MOVE, TOUCH_UP

CFG_PATH = Path("/var/mobile/Library/ZXTouch/handsfree_cfg.json")
PILL_PATH = Path("/var/mobile/Library/ZXTouch/trang-thai.txt")
STOP_FLAG = Path("/var/mobile/Library/ZXTouch/dung_auto.flag")
PAUSE_FLAG = Path("/var/mobile/Library/ZXTouch/tam_dung.flag")
BUN_NGUON = "/var/mobile/Library/ZXTouch/bin/bun-nguon"
UIALERT = "/var/jb/usr/bin/uialert"


def ask_alert(title, body, primary, secondary="", tertiary=""):
    cmd = [UIALERT, "-j", "-b", body, "-p", primary]
    if secondary:
        cmd += ["-s", secondary]
    if tertiary:
        cmd += ["-t", tertiary]
    cmd.append(title)
    r = subprocess.run(cmd, capture_output=True, text=True)
    try:
        return json.loads(r.stdout).get("button", 3)
    except Exception:
        return 3


def setup_handsfree():
    """Hộp thoại chọn nhanh ngay trên màn hình iPhone khi mở từ mục Kịch bản."""
    b1 = ask_alert("Hỗ trợ xem rảnh tay", "Bước 1: Chọn ứng dụng tự mở:", "TikTok", "YouTube", "Đang mở / Hủy")
    if b1 == 3:
        return None
    apps = [("com.ss.iphone.ugc.Ame", "TikTok"), ("com.google.ios.youtube", "YouTube"), ("", "App đang mở")]
    bundle_id, app_name = apps[min(b1, 2)]

    b2 = ask_alert("Thời gian xem mỗi video", f"Tự vuốt sang video tiếp theo ({app_name}) sau:", "15 giây", "25 giây", "45 giây")
    if b2 == 3:
        return None
    video_sec = [15, 25, 45][min(b2, 2)]

    b3 = ask_alert("Hẹn giờ tự nghỉ", "Hết giờ sẽ tự về màn hình chính & khóa màn hình:", "30 phút", "60 phút", "Không giới hạn")
    if b3 == 3:
        return None
    dur_min = [30, 60, 0][min(b3, 2)]

    return {
        "bundle_id": bundle_id,
        "app_name": app_name,
        "video_seconds": video_sec,
        "duration_minutes": dur_min,
        "sleep_when_done": True,
    }

BASE_W, BASE_H = 828.0, 1792.0
_SCALE = None


class StoppedByUser(RuntimeError):
    pass


def show_pill(msg, kind="dang"):
    try:
        PILL_PATH.write_text(f"{kind}|{msg[:72]}", encoding="utf-8")
    except Exception:
        pass


def get_scale(d):
    global _SCALE
    if _SCALE is None:
        sx, sy = 1.0, 1.0
        try:
            ok, info = d.get_screen_size()
            if ok and isinstance(info, dict):
                rw = float(info.get("width", BASE_W))
                rh = float(info.get("height", BASE_H))
                if rw > 0 and rh > rw * 1.3:
                    sx, sy = rw / BASE_W, rh / BASE_H
        except Exception:
            pass
        _SCALE = (sx, sy)
    return _SCALE


def check_controls():
    if STOP_FLAG.exists():
        raise StoppedByUser()
    while PAUSE_FLAG.exists():
        if STOP_FLAG.exists():
            raise StoppedByUser()
        time.sleep(0.4)


def swipe_next_video(d):
    """Vuốt lên mượt mà để chuyển sang video kế tiếp."""
    check_controls()
    sx, sy = get_scale(d)
    x = int(round(414 * sx))
    y1 = int(round(1360 * sy))
    y2 = int(round(460 * sy))
    steps = 12
    d.touch(TOUCH_DOWN, 5, x, y1)
    for i in range(1, steps + 1):
        time.sleep(0.016)
        y = int(round(y1 + (y2 - y1) * i / steps))
        d.touch(TOUCH_MOVE, 5, x, y)
    time.sleep(0.03)
    d.touch(TOUCH_UP, 5, x, y2)


def main():
    try:
        STOP_FLAG.unlink(missing_ok=True)
        PAUSE_FLAG.unlink(missing_ok=True)
    except Exception:
        pass

    cfg = None
    if CFG_PATH.exists():
        try:
            saved = json.loads(CFG_PATH.read_text(encoding="utf-8"))
            if saved.get("from_bubble"):
                saved["from_bubble"] = False
                CFG_PATH.write_text(json.dumps(saved, ensure_ascii=False, indent=2), encoding="utf-8")
                cfg = saved
        except Exception:
            pass
    if not cfg:
        cfg = setup_handsfree()
    if not cfg:
        return

    bundle_id = (cfg.get("bundle_id") or "").strip()
    app_name = cfg.get("app_name", "App")
    video_sec = max(5, int(cfg.get("video_seconds", 25)))
    dur_min = int(cfg.get("duration_minutes", 30))
    sleep_done = bool(cfg.get("sleep_when_done", True))

    d = zxtouch("127.0.0.1")
    try:
        if bundle_id:
            show_pill(f"Hỗ trợ xem: Đang mở {app_name}...", "dang")
            d.switch_to_app(bundle_id)
            for _ in range(8):
                check_controls()
                time.sleep(0.5)

        start_ts = time.time()
        end_ts = (start_ts + dur_min * 60) if dur_min > 0 else None
        vid_num = 1

        while True:
            check_controls()
            if end_ts is not None and time.time() >= end_ts:
                show_pill(f"Hết {dur_min} phút · Về màn hình chính & nghỉ", "xong")
                d.switch_to_app("com.apple.springboard")
                time.sleep(1.5)
                if sleep_done and os.path.exists(BUN_NGUON):
                    try:
                        subprocess.run([BUN_NGUON, "khoa"], timeout=10)
                    except Exception:
                        pass
                break

            # Đếm ngược thời gian xem video hiện tại
            for rem in range(video_sec, 0, -1):
                check_controls()
                if end_ts is not None and time.time() >= end_ts:
                    break
                if rem == video_sec or rem % 5 == 0 or rem <= 3:
                    left_min = f" · còn {max(1, int((end_ts - time.time()) // 60))}p" if end_ts else ""
                    show_pill(f"Xem rảnh tay #{vid_num} · vuốt sau {rem}s{left_min}", "dang")
                time.sleep(1.0)

            if end_ts is not None and time.time() >= end_ts:
                continue

            swipe_next_video(d)
            vid_num += 1
            time.sleep(0.6)

    except StoppedByUser:
        show_pill(f"Đã dừng xem rảnh tay (đã xem {vid_num} video)", "loi")
        try:
            STOP_FLAG.unlink(missing_ok=True)
            PAUSE_FLAG.unlink(missing_ok=True)
        except Exception:
            pass
    finally:
        d.disconnect()


if __name__ == "__main__":
    main()

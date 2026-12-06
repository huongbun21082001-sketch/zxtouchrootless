// bun-album: chon DUNG 1 video duy nhat tu Album goc va dua lien ket vao Album phu "bunDang" (0 byte dung luong).
//   bun-album count <TenAlbum>             -> in "OK <tong_so_video>"
//   bun-album stage <TenAlbum> <stt_1..N>  -> xoa lien ket cu khoi "bunDang", gan DUNG video thu <stt> vao "bunDang",
//                                             in "OK <localIdentifier> <duration_sec> <total>"
#import <Foundation/Foundation.h>
#import <Photos/Photos.h>
#include <signal.h>
#include <unistd.h>

static void quaGio(int sig) {
    (void)sig;
    fprintf(stdout, "LOI qua 60 giay, thu vien Anh khong tra loi\n");
    fflush(stdout);
    _exit(2);
}

static PHAssetCollection *findAlbumByTitle(NSString *title) {
    PHFetchResult<PHAssetCollection *> *res =
        [PHAssetCollection fetchAssetCollectionsWithType:PHAssetCollectionTypeAlbum
                                                 subtype:PHAssetCollectionSubtypeAny
                                                 options:nil];
    for (PHAssetCollection *col in res) {
        if (col.localizedTitle &&
            [col.localizedTitle compare:title options:NSCaseInsensitiveSearch] == NSOrderedSame) {
            return col;
        }
    }
    return nil;
}

static PHFetchResult<PHAsset *> *fetchVideosInAlbum(NSString *albumName) {
    PHFetchOptions *opt = [[PHFetchOptions alloc] init];
    opt.predicate = [NSPredicate predicateWithFormat:@"mediaType = %d", PHAssetMediaTypeVideo];
    opt.sortDescriptors = @[[NSSortDescriptor sortDescriptorWithKey:@"creationDate" ascending:YES]];

    NSString *lower = [[albumName lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (lower.length == 0 || [lower isEqualToString:@"gần đây"] || [lower isEqualToString:@"gan day"] || [lower isEqualToString:@"recents"]) {
        return [PHAsset fetchAssetsWithOptions:opt];
    }
    PHAssetCollection *col = findAlbumByTitle(albumName);
    if (!col) return nil;
    return [PHAsset fetchAssetsInAssetCollection:col options:opt];
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        if (argc < 3) {
            fprintf(stdout, "LOI dung: bun-album count <Album> | bun-album stage <Album> <1..N>\n");
            return 1;
        }
        signal(SIGALRM, quaGio);
        alarm(60);

        NSString *action = [NSString stringWithUTF8String:argv[1]];
        NSString *albumName = [NSString stringWithUTF8String:argv[2]];
        PHFetchResult<PHAsset *> *videos = fetchVideosInAlbum(albumName);
        if (!videos) {
            fprintf(stdout, "LOI khong tim thay album '%s'\n", argv[2]);
            return 1;
        }

        NSUInteger total = videos.count;
        if ([action isEqualToString:@"count"]) {
            fprintf(stdout, "OK %lu\n", (unsigned long)total);
            return 0;
        }

        if ([action isEqualToString:@"list"]) {
            fprintf(stdout, "OK %lu\n", (unsigned long)total);
            for (NSUInteger i = 0; i < total; i++) {
                PHAsset *a = videos[i];
                fprintf(stdout, "%lu\t%s\t%d\n", (unsigned long)(i + 1), a.localIdentifier.UTF8String, (int)llround(a.duration));
            }
            return 0;
        }

        if ([action isEqualToString:@"stage"]) {
            if (argc < 4) {
                fprintf(stdout, "LOI thieu so thu tu video (1..N)\n");
                return 1;
            }
            NSInteger idx1 = atoi(argv[3]);
            if (idx1 < 1 || (NSUInteger)idx1 > total) {
                fprintf(stdout, "LOI thu tu %ld nam ngoai pham vi 1..%lu\n", (long)idx1, (unsigned long)total);
                return 1;
            }
            PHAsset *target = videos[idx1 - 1];
            NSError *err = nil;
            BOOL ok = [[PHPhotoLibrary sharedPhotoLibrary] performChangesAndWait:^{
                PHAssetCollection *stageCol = findAlbumByTitle(@"bunDang");
                PHAssetCollectionChangeRequest *req = nil;
                if (stageCol) {
                    req = [PHAssetCollectionChangeRequest changeRequestForAssetCollection:stageCol];
                    PHFetchResult<PHAsset *> *oldAssets = [PHAsset fetchAssetsInAssetCollection:stageCol options:nil];
                    if (oldAssets.count > 0) {
                        [req removeAssets:oldAssets];
                    }
                } else {
                    req = [PHAssetCollectionChangeRequest creationRequestForAssetCollectionWithTitle:@"bunDang"];
                }
                [req addAssets:@[target]];
            } error:&err];
            alarm(0);
            if (!ok) {
                fprintf(stdout, "LOI %s\n", (err.localizedDescription ?: @"khong ro").UTF8String);
                return 1;
            }
            fprintf(stdout, "OK %s %d %lu\n", target.localIdentifier.UTF8String, (int)llround(target.duration), (unsigned long)total);
            return 0;
        }

        fprintf(stdout, "LOI lenh khong hop le: %s\n", argv[1]);
        return 1;
    }
}

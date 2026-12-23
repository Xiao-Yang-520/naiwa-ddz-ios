#import "UnzipHelper.h"
#import "miniz.h"

static NSError *NWErr(NSString *msg) {
    return [NSError errorWithDomain:@"NaiwaNSError" code:1 userInfo:@{NSLocalizedDescriptionKey: msg}];
}

BOOL NWUnzip(NSString *zipPath, NSString *destPath, NSError **error) {
    mz_zip_archive zip;
    memset(&zip, 0, sizeof(zip));
    if (!mz_zip_reader_init_file(&zip, zipPath.fileSystemRepresentation, 0)) {
        if (error) *error = NWErr(@"无法打开更新包");
        return NO;
    }
    mz_uint n = mz_zip_reader_get_num_files(&zip);
    if (n == 0) {
        mz_zip_reader_end(&zip);
        if (error) *error = NWErr(@"更新包为空");
        return NO;
    }
    if (n > 6000) {
        mz_zip_reader_end(&zip);
        if (error) *error = NWErr(@"更新包文件过多");
        return NO;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *base = [destPath stringByStandardizingPath];
    if (![fm createDirectoryAtPath:base withIntermediateDirectories:YES attributes:nil error:nil]) {
        mz_zip_reader_end(&zip);
        if (error) *error = NWErr(@"无法创建解压目录");
        return NO;
    }
    unsigned long long total = 0;
    for (mz_uint i = 0; i < n; i++) {
        mz_zip_archive_file_stat st;
        if (!mz_zip_reader_file_stat(&zip, i, &st)) {
            mz_zip_reader_end(&zip);
            if (error) *error = NWErr(@"读取更新包条目失败");
            return NO;
        }
        NSString *name = [NSString stringWithUTF8String:st.m_filename];
        if (name.length == 0) continue;
        if ([name hasPrefix:@"/"] || [name containsString:@".."]) {
            mz_zip_reader_end(&zip);
            if (error) *error = NWErr(@"更新包路径非法");
            return NO;
        }
        NSString *out = [[base stringByAppendingPathComponent:name] stringByStandardizingPath];
        if (![out isEqualToString:base] && ![out hasPrefix:[base stringByAppendingString:@"/"]]) {
            mz_zip_reader_end(&zip);
            if (error) *error = NWErr(@"更新包路径非法");
            return NO;
        }
        if (mz_zip_reader_is_file_a_directory(&zip, i)) {
            [fm createDirectoryAtPath:out withIntermediateDirectories:YES attributes:nil error:nil];
            continue;
        }
        total += st.m_uncomp_size;
        if (total > 120ULL * 1024ULL * 1024ULL) {
            mz_zip_reader_end(&zip);
            if (error) *error = NWErr(@"更新包内容过大");
            return NO;
        }
        NSString *dir = [out stringByDeletingLastPathComponent];
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        if (!mz_zip_reader_extract_to_file(&zip, i, out.fileSystemRepresentation, 0)) {
            mz_zip_reader_end(&zip);
            if (error) *error = NWErr(@"解压更新包失败");
            return NO;
        }
    }
    mz_zip_reader_end(&zip);
    return YES;
}
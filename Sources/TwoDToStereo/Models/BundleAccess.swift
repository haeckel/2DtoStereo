import Foundation

extension Bundle {
    /// SwiftPM ビルド時および .app バンドル実行時の双方で安全にリソースバンドルを解決する
    static var safeTwoDToStereoModule: Bundle? {
        // 1. .app バンドル直下 Resources 内の SwiftPM リソースバンドルを優先探索
        let bundleNames = [
            "TwoDToStereo_TwoDToStereo",
            "2DtoStereo_TwoDToStereo"
        ]
        if let resURL = Bundle.main.resourceURL {
            for name in bundleNames {
                let candidate = resURL.appendingPathComponent("\(name).bundle")
                if let b = Bundle(url: candidate) {
                    return b
                }
            }
        }
        // 2. 実行ファイルと同じディレクトリ（swift run / swift test 時）
        let execDir = Bundle.main.bundleURL
        for name in bundleNames {
            let candidate = execDir.appendingPathComponent("\(name).bundle")
            if let b = Bundle(url: candidate) {
                return b
            }
        }
        #if SWIFT_PACKAGE
        // 3. Bundle.main に直接リソースが入っている場合（build_app.sh 組み立て後）
        if Bundle.main.url(forResource: "help_ja", withExtension: "html") != nil {
            return Bundle.main
        }
        #endif
        return Bundle.main
    }

    /// 名前と拡張子でリソース URL を安全に検索（Bundle.main → SwiftPM バンドル）
    static func twoDToStereoResourceURL(forResource name: String, withExtension ext: String?) -> URL? {
        if let u = Bundle.main.url(forResource: name, withExtension: ext) {
            return u
        }
        if let u = safeTwoDToStereoModule?.url(forResource: name, withExtension: ext) {
            return u
        }
        return nil
    }
}

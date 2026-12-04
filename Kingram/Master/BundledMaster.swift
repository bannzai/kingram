extension Master {
    /// アプリに同梱した Master.json を読んだもの。最初に使った時に 1 回だけ読み、以後は同じ値を返す (画面を作り直すたびに読み直さないため)。
    /// 同梱のデータはアプリの作りが正しければ必ず読めるため、読めない時は作りの誤りとしてアプリを止める。
    static let bundled: Master = {
        do {
            return try loadBundledJSON(type: Master.self, resource: "Master")
        } catch {
            fatalError("同梱の Master.json を読めない: \(error)")
        }
    }()
}

/// 調整値。作りながら見た目と手触りで決める数で、既定値は同梱の Tuning.json にある (`documents/DIRECTION.md` の「調整値」)。
/// 計算と描画の関数に引数で渡す。
struct Tuning: Codable, Equatable {
    /// 食物繊維 1 g あたりに集まる菌の数 (匹)
    var bacteriaPerFiberGram: Double
    /// 補菌の食材 10 g あたりに集まる菌の数 (匹)
    var bacteriaPerTenGramsOfAddFood: Double
    /// 量を入れずに記録した食べたもの 1 件で、関わる菌 1 種類ごとに集まる菌の数 (匹)
    var bacteriaPerBacteriumOfMealWithoutGrams: Double
    /// お通じ 1 回で旅立つ菌の割合 (0〜1)
    var stoolDepartureRatio: Double
    /// ふりかえりで、お通じの日からさかのぼる日数
    var lookbackDaysBeforeStool: Int
    /// 腸の中に描く菌の数の上限
    var drawnBacteriaLimit: Int
    /// 菌の大きさの倍率
    var bacteriumScale: Double
    /// 菌が 1 往復する秒数の下限
    var wiggleSecondsLowerBound: Double
    /// 菌が 1 往復する秒数の上限
    var wiggleSecondsUpperBound: Double
    /// 腸内SNS を開いた時に、同梱の見本から選んで並べる投稿の数
    var gutPostsPerOpen: Int
    /// Widget の腸の中に描く菌の数の上限
    var widgetDrawnBacteriaLimit: Int
    /// Widget の菌の大きさの倍率 (腸ごと縮めて描くため、菌の画面より大きくする)
    var widgetBacteriumScale: Double
    /// つながりの画面で、光っていない段の要素を出す不透明度 (0〜1。光っている要素は 1)
    var connectionDimmedNodeOpacity: Double
}

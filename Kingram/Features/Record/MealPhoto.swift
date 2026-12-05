import PhotosUI
import SwiftUI
import UIKit

/// 写真を送る前に縮める長辺 (px)。1092: Claude の vision の資料で、縮められずに約 1,600 token になる大きさ (1092 × 1092 で 1,590 token) で、
/// 食材を見分けるのに足りる。Functions の 1 回の費用の見積もり (functions/src/ai_call_limit.ts の MAX_IMAGE_TOKENS) より小さく収まる
private let mealPhotoLongEdge: CGFloat = 1092

/// 送る JPEG の画質。0.7: 縮めた写真を数百 KB に収め、食材を見分ける細部を残す値
private let mealPhotoJPEGQuality: CGFloat = 0.7

/// 写真を長辺 `mealPhotoLongEdge` 以下に縮めた JPEG を返す。もとから小さい写真は大きくしない。JPEG にできない時は nil
func mealPhotoJPEGData(image: UIImage) -> Data? {
    let scale = min(1, mealPhotoLongEdge / max(image.size.width, image.size.height, 1))
    let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        .jpegData(compressionQuality: mealPhotoJPEGQuality)
}

/// 写真の候補の画面で「記録する」を押せるかを返す。残した候補が 1 つ以上あり、どの量の入力も空か読める数の時だけ押せる。
/// 量を入れていない候補 (`gramsInputs` に無い) は空の入力 ("") と同じく、量の無い記録として保存できる
func isMealPhotoCandidatesRecordable(keptFoods: [Food], gramsInputs: [Food.ID: String]) -> Bool {
    !keptFoods.isEmpty && keptFoods.allSatisfy { isMealGramsInputSavable(text: gramsInputs[$0.id] ?? "") }
}

/// 写真の解析の途中と結果。
enum MealPhotoAnalysis: Equatable {
    /// 送って答えを待っている
    case analyzing
    /// 候補を受け取った。候補の確かめの画面を出す
    case candidates([Food.ID])
    /// 上限に達した (今日は使えない)
    case limitReached
    /// 送れなかった・答えを読めなかった
    case failed
}

/// 写真で食べたものを記録する入口。押すと写真を撮るかライブラリから選ぶかを選べ、選んだ写真をサーバーに送って候補を受け取る。
/// 候補は `MealPhotoCandidatesSheet` で確かめてから記録にする (AI の答えをそのまま記録にしない。issue #28)。
struct MealPhotoButton: View {
    /// 写真を送るサーバー
    let server: any KingramServer
    /// 候補の名前を引く同梱のデータ
    let master: Master
    /// 確かめた候補を、食材と量 (g。入れていない時は nil) の並びで渡す
    let onRecord: ([(food: Food, grams: Double?)]) -> Void

    /// ライブラリから選んだ写真
    @State private var pickedItem: PhotosPickerItem?
    /// ライブラリの選択の画面を出しているか
    @State private var isLibraryPresented = false
    /// カメラの画面を出しているか
    @State private var isCameraPresented = false
    /// 解析の途中と結果。nil の時は何もしていない
    @State private var analysis: MealPhotoAnalysis?
    /// 最後に始めた解析の番号。先に始めた解析の答えが後から返っても、今の解析の結果を上書きしないために使う
    @State private var latestAnalysisNumber = 0

    /// カメラの印のボタン。解析の途中は回る印に変える
    var body: some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("写真を撮る", systemImage: "camera") { isCameraPresented = true }
            }
            Button("ライブラリから選ぶ", systemImage: "photo.on.rectangle") { selectPhotoFromLibrary() }
        } label: {
            Group {
                if analysis == .analyzing {
                    ProgressView()
                } else {
                    Image(systemName: "camera")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.green)
                }
            }
            // 32pt: 隣の「＋」と同じ、指で押し分けられる大きさ
            .frame(width: 32, height: 32)
            .contentShape(Rectangle())
        }
        .disabled(analysis == .analyzing)
        .accessibilityLabel("写真から食べたものを足す")
        .accessibilityIdentifier("record_add_meal_photo")
        .photosPicker(isPresented: $isLibraryPresented, selection: $pickedItem, matching: .images)
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            pickedItem = nil
            // 写真を読み込む間も解析の途中として扱い、入口を押せなくする (読み込みの間に次の写真を選んで解析が 2 つ並ばないため)
            analysis = .analyzing
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                    analysis = .failed
                    return
                }
                await analyze(image: image)
            }
        }
        .fullScreenCover(isPresented: $isCameraPresented) {
            CameraPicker { image in
                isCameraPresented = false
                if let image {
                    Task { await analyze(image: image) }
                }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: candidatesBinding) {
            if case .candidates(let foodIDs) = analysis {
                MealPhotoCandidatesSheet(foods: foodIDs.compactMap { foodID in master.foods.first { $0.id == foodID } }) { selections in
                    analysis = nil
                    onRecord(selections)
                }
            }
        }
        .alert("写真の解析は今日は使えません", isPresented: alertBinding(analysis: .limitReached)) {
            Button("OK") { analysis = nil }
        } message: {
            Text("食材の一覧から選んで記録できます")
        }
        .alert("写真を読み取れませんでした", isPresented: alertBinding(analysis: .failed)) {
            Button("OK") { analysis = nil }
        } message: {
            Text("通信を確かめてもう一度選ぶか\n食材の一覧から選んで記録してください")
        }
    }

    /// ライブラリの選択の画面を出す。UI テストのサーバーの時は、iOS の写真の選択の画面を UI テストから操作しにくいため、決まった写真をすぐ送る
    private func selectPhotoFromLibrary() {
        #if DEBUG
            if server is UITestKingramServer {
                Task { await analyze(image: UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in }) }
                return
            }
        #endif
        isLibraryPresented = true
    }

    /// `image` を縮めてサーバーに送り、答えで `analysis` を置き換える
    private func analyze(image: UIImage) async {
        guard let jpegData = mealPhotoJPEGData(image: image) else {
            analysis = .failed
            return
        }
        analysis = .analyzing
        latestAnalysisNumber += 1
        let analysisNumber = latestAnalysisNumber
        let answer = try? await server.analyzeMealPhoto(jpegData: jpegData)
        guard analysisNumber == latestAnalysisNumber, analysis == .analyzing else { return }
        switch answer {
        case .foodIDs(let foodIDs): analysis = .candidates(foodIDs)
        case .limitReached: analysis = .limitReached
        case nil: analysis = .failed
        }
    }

    /// 候補の確かめの画面を出しているか。閉じたら解析の結果を捨てる
    private var candidatesBinding: Binding<Bool> {
        Binding(
            get: { if case .candidates = analysis { true } else { false } },
            set: { isPresented in if !isPresented { analysis = nil } })
    }

    /// `analysis` の時に出す案内を出しているか。閉じたら解析の結果を捨てる
    private func alertBinding(analysis shownAnalysis: MealPhotoAnalysis) -> Binding<Bool> {
        Binding(
            get: { analysis == shownAnalysis },
            set: { isPresented in if !isPresented { analysis = nil } })
    }
}

/// 写真から受け取った食材の候補を確かめる画面。候補を外し、量を入れて (空のままでもよい) から記録する。
struct MealPhotoCandidatesSheet: View {
    /// 受け取った候補の食材
    let foods: [Food]
    /// 記録を押した時に、残した食材と量 (g) を渡す
    let onRecord: ([(food: Food, grams: Double?)]) -> Void

    /// 外した食材の ID
    @State private var removedFoodIDs: Set<Food.ID> = []
    /// 食材ごとに入れている量の文字
    @State private var gramsInputs: [Food.ID: String] = [:]
    /// 記録を押したか。閉じる動きの間にもう一度押して、同じ記録を 2 回入れないために持つ
    @State private var isRecorded = false
    /// 記録せずに閉じる
    @Environment(\.dismiss) private var dismiss

    /// 残している候補
    private var keptFoods: [Food] {
        foods.filter { !removedFoodIDs.contains($0.id) }
    }

    /// 候補の行の並びと、記録のボタン
    var body: some View {
        NavigationStack {
            List {
                if keptFoods.isEmpty {
                    Text(foods.isEmpty ? "写真から食材を見つけられませんでした" : "候補をすべて外しました")
                        .foregroundStyle(Color.secondary)
                        .accessibilityIdentifier("meal_photo_no_candidates")
                }
                ForEach(keptFoods) { food in
                    HStack {
                        Text(food.name)
                            .foregroundStyle(Color.primary)
                        Spacer()
                        TextField("量 (g)", text: gramsInputBinding(foodID: food.id))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            // 72pt: 4 桁と小数が収まる幅
                            .frame(width: 72)
                            .accessibilityIdentifier("meal_photo_candidate_grams_\(food.id)")
                        Button {
                            removedFoodIDs.insert(food.id)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Color.secondary)
                                // 32pt: 指で押し分けられる大きさ
                                .frame(width: 32, height: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(food.name) を外す")
                        .accessibilityIdentifier("meal_photo_candidate_remove_\(food.id)")
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("meal_photo_candidate_\(food.id)")
                }
            }
            .navigationTitle("写真の食材")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("記録する") {
                        isRecorded = true
                        // 入れていない量は空の入力 ("") と同じく、量の無い記録にする
                        onRecord(keptFoods.map { food in (food, parseGrams(text: gramsInputs[food.id] ?? "")) })
                    }
                    .disabled(isRecorded || !isMealPhotoCandidatesRecordable(keptFoods: keptFoods, gramsInputs: gramsInputs))
                    .accessibilityIdentifier("meal_photo_record")
                }
            }
        }
        .tint(Palette.green)
    }

    /// `foodID` の量の入力欄の値
    private func gramsInputBinding(foodID: Food.ID) -> Binding<String> {
        Binding(get: { gramsInputs[foodID] ?? "" }, set: { gramsInputs[foodID] = $0 })
    }
}

/// カメラで写真を 1 枚撮る画面 (UIKit の UIImagePickerController)。撮った写真か、閉じた時は nil を渡す
private struct CameraPicker: UIViewControllerRepresentable {
    /// 撮った写真か nil を受け取る
    let onFinish: (UIImage?) -> Void

    /// カメラの画面を作る
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.delegate = context.coordinator
        return controller
    }

    /// 変えるものは無い
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    /// 撮り終わりを受け取る delegate を作る
    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    /// UIImagePickerController の撮り終わりを `onFinish` に渡す delegate。UIKit の delegate は NSObject の class が要るため class にしている
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        /// 撮った写真か nil を受け取る
        let onFinish: (UIImage?) -> Void

        /// `onFinish` に渡す delegate を作る。class には memberwise init が無いため書く
        init(onFinish: @escaping (UIImage?) -> Void) {
            self.onFinish = onFinish
        }

        /// 撮った写真を渡す
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish(info[.originalImage] as? UIImage)
        }

        /// 撮らずに閉じた
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}

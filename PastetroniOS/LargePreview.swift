import SwiftUI

/// Shows more of an item while the user touches and holds it.
struct LargePreview: View {
    let item: ClipboardItem
    let mirror: HistoryMirror

    @State private var image: UIImage?
    @State private var error: String?

    /// More does not fit on the screen, and long texts take a while to lay out.
    private static let maximumLength = 3000

    var body: some View {
        if item.imageType != nil {
            // iOS measures the preview only once, so its size must not depend on the download.
            Color(.secondarySystemBackground)
                .aspectRatio(aspectRatio, contentMode: .fit)
                .frame(idealWidth: 600)
                .overlay {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit().background(Checkerboard())
                    }
                }
                .overlay(alignment: .bottom) { downloadState.padding() }
                .task { await loadImage() }
                .accessibilityLabel("Image")
        } else {
            HStack {
                if let code = item.colorCode { ColorSwatch(code: code) }
                Text(item.text.prefix(Self.maximumLength))
            }
            .padding()
            .frame(idealWidth: 600, alignment: .leading)
        }
    }

    @ViewBuilder private var downloadState: some View {
        if let error {
            Text(error)
                .font(.footnote)
                .padding(8)
                .background(.regularMaterial, in: .rect(cornerRadius: 8))
        } else if let id = item.syncID, let progress = mirror.progressOfDownloads[id] {
            ProgressView(value: progress)
        }
    }

    private var aspectRatio: CGFloat {
        guard let width = item.imageWidth, let height = item.imageHeight, width > 0, height > 0 else { return 1 }
        // Very long or wide images would leave no room for the menu, or become invisible.
        return min(max(CGFloat(width) / CGFloat(height), 0.5), 4)
    }

    private func loadImage() async {
        image = item.preview.flatMap(UIImage.init)
        do {
            guard let data = try await mirror.content(of: item).image?.data else { return }
            // Decodes only as many pixels as the screen can show.
            image = await UIImage(data: data)?.fitting(2000)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

extension UIImage {
    fileprivate func fitting(_ pixels: CGFloat) async -> UIImage? {
        let scale = min(1, pixels / max(size.width, size.height))
        return await byPreparingThumbnail(ofSize: CGSize(width: size.width * scale, height: size.height * scale))
    }
}

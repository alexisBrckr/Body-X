import SwiftUI
import UIKit
import AVFoundation
import Photos

/// Photo de profil : choisir une photo, en prendre une, ou personnaliser avec un emoji.
/// Utilisé dans Profil et dans Amis : les deux lisent et écrivent les mêmes réglages,
/// donc la photo est toujours la même partout.
struct ProfilePhotoControl<Label: View>: View {
    let initials: String
    @ViewBuilder var label: () -> Label

    @AppStorage("profile.imageBase64") private var imageBase64: String = ""
    @AppStorage("profile.customEmoji") private var customEmoji: String = ""
    @AppStorage("profile.customEmojiBgHex") private var customEmojiBgHex: String = "#C084FC"

    @State private var showSourceDialog = false
    @State private var showPicker = false
    @State private var sourceType: UIImagePickerController.SourceType = .photoLibrary
    @State private var showEmojiEditor = false
    @State private var cropItem: CropItem?
    @State private var alertMessage = ""
    @State private var showAlert = false

    private let emojiSuggestions: [String] = ["😀","😎","🥰","😘","🤩","😈","🥳","🤍","🔥","✨","🌹","🦋","🍸","🎵","☕️","🌙"]
    private let emojiColorPresets: [Color] = [
        Color(hex: "#C084FC"), Color(hex: "#F472B6"), Color(hex: "#60A5FA"),
        Color(hex: "#34D399"), Color(hex: "#F59E0B"), Color(hex: "#F87171"),
        Color(hex: "#A3A3A3"), Color(hex: "#1F2937")
    ]

    var body: some View {
        Button { showSourceDialog = true } label: { label() }
            .buttonStyle(.plain)
            .confirmationDialog(L10n.text("Photo de profil", "Profile photo"), isPresented: $showSourceDialog, titleVisibility: .visible) {
                Button(L10n.text("Choisir une photo", "Choose a photo")) { requestPhotoLibraryAccessAndPresentPicker() }
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button(L10n.text("Prendre une photo", "Take a photo")) { requestCameraAccessAndPresentPicker() }
                }
                if let current = currentPhoto {
                    Button(L10n.text("Recadrer la photo", "Crop photo")) { cropItem = CropItem(image: current) }
                }
                Button(L10n.text("Personnaliser avec un emoji", "Customize with emoji")) { showEmojiEditor = true }
                if !imageBase64.isEmpty || !customEmoji.isEmpty {
                    Button(L10n.text("Supprimer la photo", "Delete photo"), role: .destructive) {
                        imageBase64 = ""
                        customEmoji = ""
                    }
                }
                Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
            }
            .sheet(isPresented: $showPicker) {
                ImagePicker(sourceType: sourceType, allowsEditing: false) { image in
                    // Le recadrage s'ouvre une fois le sélecteur refermé.
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 450_000_000)
                        cropItem = CropItem(image: image)
                    }
                }
            }
            .fullScreenCover(item: $cropItem) { item in
                AvatarCropView(image: item.image) { cropped in
                    if let jpegData = cropped.jpegData(compressionQuality: 0.85) {
                        imageBase64 = jpegData.base64EncodedString()
                        customEmoji = ""
                    }
                }
            }
            .sheet(isPresented: $showEmojiEditor) { emojiEditor }
            .alert(L10n.text("Accès requis", "Access required"), isPresented: $showAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage)
            }
    }

    private var currentPhoto: UIImage? {
        guard !imageBase64.isEmpty, let data = Data(base64Encoded: imageBase64) else { return nil }
        return UIImage(data: data)
    }

    // MARK: Emoji

    private var emojiEditor: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    AvatarView(initials: initials, gender: nil, photoDataBase64: "",
                               customEmoji: customEmoji, customEmojiBackgroundHex: customEmojiBgHex,
                               size: 92, respectsPrivacyMode: false)
                        .padding(.top, 6)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Emoji").font(.system(size: 13, weight: .semibold)).foregroundColor(.secondary)

                        TextField(L10n.text("Emoji personnalisé", "Custom emoji"), text: Binding(
                            get: { customEmoji },
                            set: { newValue in
                                let emoji = InputSanitizer.cleanEmoji(newValue)
                                customEmoji = emoji
                                if !emoji.isEmpty { imageBase64 = "" }
                            }
                        ))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 10) {
                            ForEach(emojiSuggestions, id: \.self) { emoji in
                                Button {
                                    customEmoji = InputSanitizer.cleanEmoji(emoji)
                                    imageBase64 = ""
                                } label: {
                                    Text(emoji)
                                        .font(.system(size: 24))
                                        .frame(width: 40, height: 40)
                                        .background(Color.themeSurface)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(L10n.text("Couleur de fond", "Background color"))
                            .font(.system(size: 13, weight: .semibold)).foregroundColor(.secondary)

                        HStack(spacing: 12) {
                            ForEach(Array(emojiColorPresets.enumerated()), id: \.offset) { _, color in
                                Button { customEmojiBgHex = color.toHexString() } label: {
                                    Circle()
                                        .fill(color)
                                        .frame(width: 30, height: 30)
                                        .overlay(Circle().stroke(customEmojiBgHex == color.toHexString() ? Color.themeAccent : Color.clear, lineWidth: 2))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            .navigationTitle(L10n.text("Avatar Emoji", "Emoji Avatar"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("OK") {
                        if !customEmoji.isEmpty { imageBase64 = "" }
                        showEmojiEditor = false
                    }
                    .foregroundColor(.themeAccent)
                }
            }
        }
    }

    // MARK: Accès photothèque et caméra

    private func requestPhotoLibraryAccessAndPresentPicker() {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized, .limited:
            presentPicker(.photoLibrary)
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { newStatus in
                Task { @MainActor in
                    if newStatus == .authorized || newStatus == .limited { presentPicker(.photoLibrary) }
                    else { show(L10n.text("Autorise l’accès aux photos dans Réglages > Body X > Photos.",
                                          "Allow photo access in Settings > Body X > Photos.")) }
                }
            }
        case .denied, .restricted:
            show(L10n.text("Autorise l’accès aux photos dans Réglages > Body X > Photos.",
                           "Allow photo access in Settings > Body X > Photos."))
        @unknown default:
            show(L10n.text("Impossible d’accéder à la photothèque pour le moment.",
                           "Unable to access the photo library right now."))
        }
    }

    private func requestCameraAccessAndPresentPicker() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            show(L10n.text("La caméra n’est pas disponible sur cet appareil.", "The camera is not available on this device."))
            return
        }
        let cameraDenied = L10n.text("Autorise l’accès à la caméra dans Réglages > Body X > Appareil photo.",
                                     "Allow camera access in Settings > Body X > Camera.")
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            presentPicker(.camera)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                Task { @MainActor in
                    if granted { presentPicker(.camera) } else { show(cameraDenied) }
                }
            }
        case .denied, .restricted:
            show(cameraDenied)
        @unknown default:
            show(L10n.text("Impossible d’accéder à la caméra pour le moment.", "Unable to access the camera right now."))
        }
    }

    private func presentPicker(_ type: UIImagePickerController.SourceType) {
        showSourceDialog = false
        sourceType = type
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            showPicker = true
        }
    }

    private func show(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}


// MARK: - Recadrage de la photo de profil

private struct CropItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Recadrage circulaire : glisser pour déplacer, pincer pour zoomer. Résultat carré 512 × 512.
struct AvatarCropView: View {
    let image: UIImage
    let onDone: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    private let source: UIImage
    @State private var zoom: CGFloat = 1
    @State private var lastZoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    private static let maxZoom: CGFloat = 6
    private static let outputSize: CGFloat = 512

    init(image: UIImage, onDone: @escaping (UIImage) -> Void) {
        self.image = image
        self.onDone = onDone
        self.source = Self.normalized(image)
    }

    var body: some View {
        GeometryReader { geo in
            let d = max(min(geo.size.width, geo.size.height - 220) - 48, 120)
            let base = d / min(source.size.width, source.size.height)
            ZStack {
                Color.black.ignoresSafeArea()
                Image(uiImage: source)
                    .resizable()
                    .frame(width: source.size.width * base * zoom, height: source.size.height * base * zoom)
                    .offset(offset)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    .gesture(dragGesture(d: d, base: base))
                    .simultaneousGesture(zoomGesture(d: d, base: base))
                    .accessibilityHidden(true)
                // Masque : assombrit tout sauf le cercle
                Rectangle().fill(Color.black.opacity(0.62))
                    .mask {
                        ZStack {
                            Rectangle()
                            Circle().frame(width: d, height: d).blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }
                    .allowsHitTesting(false)
                    .ignoresSafeArea()
                Circle().stroke(.white.opacity(0.9), lineWidth: 1.5)
                    .frame(width: d, height: d).allowsHitTesting(false)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)

                VStack {
                    HStack {
                        Button(L10n.text("Annuler", "Cancel")) { dismiss() }
                        Spacer()
                        Button(L10n.text("Réinitialiser", "Reset")) {
                            withAnimation(.easeOut(duration: 0.2)) { zoom = 1; lastZoom = 1; offset = .zero; lastOffset = .zero }
                        }
                        .disabled(zoom == 1 && offset == .zero)
                        Spacer()
                        Button(L10n.text("Choisir", "Done")) {
                            onDone(render(d: d, base: base))
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 20).padding(.top, 12)
                    Spacer()
                    Text(L10n.text("Pince pour zoomer, glisse pour cadrer", "Pinch to zoom, drag to frame"))
                        .font(.footnote).foregroundColor(.white.opacity(0.7)).padding(.bottom, 24)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: Gestes

    private func clamped(_ o: CGSize, zoom z: CGFloat, d: CGFloat, base: CGFloat) -> CGSize {
        let maxX = max((source.size.width * base * z - d) / 2, 0)
        let maxY = max((source.size.height * base * z - d) / 2, 0)
        return CGSize(width: min(max(o.width, -maxX), maxX), height: min(max(o.height, -maxY), maxY))
    }

    private func dragGesture(d: CGFloat, base: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { value in
                offset = clamped(CGSize(width: lastOffset.width + value.translation.width,
                                        height: lastOffset.height + value.translation.height),
                                 zoom: zoom, d: d, base: base)
            }
            .onEnded { _ in lastOffset = offset }
    }

    private func zoomGesture(d: CGFloat, base: CGFloat) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                zoom = min(max(lastZoom * value.magnification, 1), Self.maxZoom)
                offset = clamped(offset, zoom: zoom, d: d, base: base)
            }
            .onEnded { _ in
                lastZoom = zoom
                lastOffset = offset
            }
    }

    // MARK: Rendu

    private func render(d: CGFloat, base: CGFloat) -> UIImage {
        let s = base * zoom
        let side = d / s                                   // côté du carré à garder, en points de l'image
        let x = source.size.width / 2 - offset.width / s - side / 2
        let y = source.size.height / 2 - offset.height / s - side / 2
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let out = CGSize(width: Self.outputSize, height: Self.outputSize)
        let k = Self.outputSize / side
        return UIGraphicsImageRenderer(size: out, format: format).image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(origin: .zero, size: out))
            source.draw(in: CGRect(x: -x * k, y: -y * k,
                                   width: source.size.width * k, height: source.size.height * k))
        }
    }

    /// Redessine l'image à l'endroit (orientation EXIF) et limite sa taille pour garder le recadrage fluide.
    private static func normalized(_ image: UIImage) -> UIImage {
        let maxSide: CGFloat = 2048
        let longest = max(image.size.width, image.size.height)
        let ratio = longest > maxSide ? maxSide / longest : 1
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

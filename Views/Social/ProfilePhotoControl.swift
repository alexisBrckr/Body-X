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
                ImagePicker(sourceType: sourceType, allowsEditing: true) { image in
                    if let jpegData = image.jpegData(compressionQuality: 0.85) {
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

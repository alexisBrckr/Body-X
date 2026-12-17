import SwiftUI
import Combine
import MapKit
import UIKit

struct AddressSuggestion: Identifiable {
    let title: String
    let subtitle: String
    var completion: MKLocalSearchCompletion? = nil

    var id: String {
        "\(title)\u{1F}\(subtitle)"
    }
}

/// Un lieu retrouvé : coordonnées exactes, et ville / rue quand elles sont connues.
struct ResolvedPlace {
    let coordinate: CLLocationCoordinate2D
    let city: String?
    let street: String?
}

enum PlaceResolver {
    private static func place(from mapItem: MKMapItem) -> ResolvedPlace {
        let placemark = mapItem.placemark
        let street = [placemark.subThoroughfare, placemark.thoroughfare].compactMap { $0 }.joined(separator: " ")
        return ResolvedPlace(
            coordinate: placemark.coordinate,
            city: placemark.locality ?? placemark.subAdministrativeArea,
            street: street.isEmpty ? mapItem.name : street
        )
    }

    /// Coordonnées exactes d'une suggestion choisie (adresse, commerce, lieu).
    static func resolve(_ suggestion: AddressSuggestion) async -> ResolvedPlace? {
        let request: MKLocalSearch.Request
        if let completion = suggestion.completion {
            request = MKLocalSearch.Request(completion: completion)
        } else {
            request = MKLocalSearch.Request()
            request.naturalLanguageQuery = [suggestion.title, suggestion.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")
        }
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
        return place(from: item)
    }

    /// Retrouve un lieu à partir d'un texte libre : géocodeur Apple, puis recherche de lieux, puis la ville seule.
    static func locate(address: String, city: String) async -> ResolvedPlace? {
        let full = [address, city].filter { !$0.isEmpty }.joined(separator: ", ")
        if !full.isEmpty {
            if let mark = try? await CLGeocoder().geocodeAddressString(full).first, let location = mark.location {
                return ResolvedPlace(coordinate: location.coordinate, city: mark.locality, street: nil)
            }
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = full
            if let item = try? await MKLocalSearch(request: request).start().mapItems.first { return place(from: item) }
        }
        if !city.isEmpty, !address.isEmpty,
           let mark = try? await CLGeocoder().geocodeAddressString(city).first, let location = mark.location {
            return ResolvedPlace(coordinate: location.coordinate, city: mark.locality, street: nil)
        }
        return nil
    }

    /// Adresse d'un point posé à la main sur la carte.
    static func reverse(_ coordinate: CLLocationCoordinate2D) async -> ResolvedPlace? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return nil }
        let street = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
        return ResolvedPlace(coordinate: coordinate, city: mark.locality ?? mark.subAdministrativeArea,
                             street: street.isEmpty ? mark.name : street)
    }
}

/// Choisir un point sur la carte, n'importe où dans le monde : recherche d'un lieu ou toucher la carte.
struct MapPinPickerView: View {
    let initial: CLLocationCoordinate2D?
    var startQuery: String = ""
    let onPick: (CLLocationCoordinate2D) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var picked: CLLocationCoordinate2D?
    @State private var position: MapCameraPosition
    @State private var searchText = ""
    @State private var notFound = false

    init(initial: CLLocationCoordinate2D?, startQuery: String = "", onPick: @escaping (CLLocationCoordinate2D) -> Void) {
        self.initial = initial
        self.startQuery = startQuery
        self.onPick = onPick
        _picked = State(initialValue: initial)
        if let initial {
            _position = State(initialValue: .region(MKCoordinateRegion(
                center: initial, span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01))))
        } else {
            // Vue du monde entier : on peut aller n'importe où.
            _position = State(initialValue: .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 25, longitude: 10),
                span: MKCoordinateSpan(latitudeDelta: 120, longitudeDelta: 300))))
        }
    }

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                Map(position: $position) {
                    if let picked { Marker("", coordinate: picked).tint(.purple) }
                }
                .onTapGesture { point in
                    if let coordinate = proxy.convert(point, from: .local) { picked = coordinate }
                }
            }
            .overlay(alignment: .top) {
                Text(notFound ? L10n.text("Lieu introuvable : touche la carte pour placer le point", "Place not found: tap the map to drop the pin")
                     : picked == nil ? L10n.text("Cherche un lieu ou touche la carte pour placer le point", "Search a place or tap the map to drop the pin")
                     : L10n.text("Touche ailleurs pour déplacer le point", "Tap elsewhere to move the pin"))
                    .font(.footnote.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 10)
            }
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: L10n.text("Ville, adresse, lieu (monde entier)", "City, address, place (worldwide)"))
            .onSubmit(of: .search) { Task { await search(searchText) } }
            .task {
                if initial == nil, !startQuery.isEmpty { await search(startQuery, dropPin: false) }
            }
            .navigationTitle(L10n.text("Placer sur la carte", "Place on map"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.text("Annuler", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("Valider", "Done")) {
                        if let picked { onPick(picked) }
                        dismiss()
                    }
                    .disabled(picked == nil)
                }
            }
        }
    }

    private func search(_ text: String, dropPin: Bool = true) async {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else {
            notFound = dropPin
            return
        }
        notFound = false
        let coordinate = item.placemark.coordinate
        if dropPin { picked = coordinate }
        position = .region(MKCoordinateRegion(center: coordinate, span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)))
    }
}

final class AddressAutocompleteService: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published private(set) var suggestions: [AddressSuggestion] = []

    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest, .query]
    }

    func updateQuery(_ address: String, cityHint: String) {
        let cleanedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedCity = cityHint.trimmingCharacters(in: .whitespacesAndNewlines)

        guard cleanedAddress.count >= 2 else {
            suggestions = []
            return
        }

        completer.queryFragment = cleanedCity.isEmpty ? cleanedAddress : "\(cleanedAddress), \(cleanedCity)"
    }

    func clear() {
        completer.queryFragment = ""
        suggestions = []
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        guard !completer.queryFragment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            suggestions = []
            return
        }
        suggestions = completer.results.map {
            AddressSuggestion(title: $0.title, subtitle: $0.subtitle, completion: $0)
        }
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        suggestions = []
    }
}

struct ImagePicker: UIViewControllerRepresentable {
    let sourceType: UIImagePickerController.SourceType
    let allowsEditing: Bool
    let onImagePicked: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = sourceType
        picker.allowsEditing = allowsEditing
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onImagePicked: onImagePicked, dismiss: dismiss)
    }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onImagePicked: (UIImage) -> Void
        let dismiss: DismissAction

        init(onImagePicked: @escaping (UIImage) -> Void, dismiss: DismissAction) {
            self.onImagePicked = onImagePicked
            self.dismiss = dismiss
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage) {
                onImagePicked(image)
            }
            dismiss()
        }
    }
}

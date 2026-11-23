import PhotosUI
import SwiftUI

/// The Profile tab: photo and name, followers and following, stats, charts, your bars, badges and scan history.
/// Find people on the left of the bar, settings (edit, about, sign out, delete) behind the gear.
struct ProfileView: View {
    let profile: Profile
    /// Changes when the history may be stale (the scanner just closed).
    var refreshToken = 0
    /// Open follow requests changed, for the tab's badge.
    var onFollowRequestsChanged: (Int) -> Void = { _ in }

    @Environment(AppEnvironment.self) private var environment
    @Environment(SessionModel.self) private var session
    @State private var stats: ProfileStatsModel?
    @State private var insights: ProfileInsightsModel?
    @State private var isPhotoPickerPresented = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var cropRequest: CropRequest?
    @State private var isPhotoSaving = false
    @State private var photoError: String?
    @State private var history: ScanHistoryModel?
    @State private var badges: BadgesModel?
    @State private var social: SocialProfile?
    @Namespace private var scanTransition

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    header
                    if let stats {
                        ProfileStatsCard(model: stats)
                    }
                    if let insights {
                        ProfileInsightsSection(model: insights)
                    }
                    if let badges {
                        BadgesCard(model: badges)
                    }
                    if let history {
                        ScanHistoryGrid(model: history, namespace: scanTransition)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.l)
            }
            .screenBackground()
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Scan.self) { scan in
                ScanDetailView(scan: scan, service: environment.scans)
                    .navigationTransition(.zoom(sourceID: scan.id, in: scanTransition))
            }
            .peopleDestinations(me: profile.id, scanZoom: scanTransition, environment: environment)
            .refreshable { await reload() }
            // Back from requests, a list or someone's profile: the counts may have changed.
            .onAppear { Task { await loadSocial() } }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink(value: PeopleRoute.find) {
                        Image(systemName: "person.badge.plus")
                    }
                    .accessibilityLabel("Find people")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView(profile: profile)
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
        }
        .onAppear {
            if stats == nil { stats = ProfileStatsModel(profiles: environment.profiles, userId: profile.id) }
            if insights == nil { insights = ProfileInsightsModel(profiles: environment.profiles, userId: profile.id) }
            if history == nil { history = ScanHistoryModel(service: environment.scans, userId: profile.id) }
            if badges == nil { badges = BadgesModel(profiles: environment.profiles, bars: environment.bars, store: environment.store, userId: profile.id) }
        }
        .sheet(item: Binding(get: { badges?.unlocked }, set: { if $0 == nil { badges?.unlockDismissed() } })) { kind in
            BadgeUnlockedSheet(kind: kind) { badges?.unlockDismissed() }
        }
        .task(id: "\(history == nil)-\(refreshToken)") { await reload() }
        .photosPicker(isPresented: $isPhotoPickerPresented, selection: $pickedPhoto, matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            pickedPhoto = nil
            Task { await framePhoto(from: item) }
        }
        .photoCropper($cropRequest) { cropped in
            Task { await setPhoto(cropped) }
        }
        .alert("Couldn't save your photo", isPresented: Binding(get: { photoError != nil }, set: { if !$0 { photoError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(photoError ?? "")
        }
        .sensoryFeedback(Haptics.error, trigger: photoError) { _, new in new != nil }
    }

    private var header: some View {
        VStack(spacing: Spacing.s) {
            Menu {
                Button(profile.avatarPath == nil ? "Add a photo" : "Change photo", systemImage: "photo") {
                    isPhotoPickerPresented = true
                }
                if profile.avatarPath != nil {
                    Button("Remove photo", systemImage: "trash", role: .destructive) {
                        Task { await removePhoto() }
                    }
                }
            } label: {
                Avatar(name: profile.displayName, color: profile.avatarColor, photoPath: profile.avatarPath, size: .xl)
                    .overlay {
                        if isPhotoSaving {
                            Circle()
                                .fill(Color.stout.opacity(0.55))
                                .overlay { ProgressView().tint(.foam) }
                                .transition(.opacity)
                                .accessibilityLabel("Saving your photo")
                        }
                    }
                    .animation(Motion.quick, value: isPhotoSaving)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: isPhotoSaving ? "ellipsis" : "camera.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.stout)
                            .frame(width: 30, height: 30)
                            .background(Color.foam, in: Circle())
                            .overlay { Circle().stroke(Color.stout, lineWidth: 2) }
                            .symbolEffect(.pulse, isActive: isPhotoSaving)
                    }
            }
            .accessibilityLabel(profile.avatarPath == nil ? "Add a profile photo" : "Change your profile photo")
            .disabled(isPhotoSaving)
            VStack(spacing: Spacing.xxs) {
                Text(profile.displayName)
                    .textStyle(.title)
                    .foregroundStyle(.foam)
                Text("@\(profile.username)")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)

            FollowCounts(profile: social, userId: profile.id, name: CompetitionCopy.firstName(profile.displayName))
            if let requests = social?.pendingRequests, requests > 0 {
                NavigationLink(value: PeopleRoute.requests) {
                    Label(requests == 1 ? "1 follow request" : "\(requests) follow requests", systemImage: "person.badge.clock.fill")
                        .textStyle(.callout)
                        .fontWeight(.semibold)
                        .foregroundStyle(.stout)
                        .padding(.horizontal, Spacing.m)
                        .frame(minHeight: 36)
                        .background(Color.gold, in: Capsule())
                        .frame(minHeight: Spacing.minTouchTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.m)
        .animation(Motion.standard, value: social)
    }

    private func loadSocial() async {
        guard let loaded = try? await environment.social.profile(userId: profile.id) else { return }
        social = loaded
        onFollowRequestsChanged(loaded.pendingRequests)
    }

    private func reload() async {
        async let stats: Void? = stats?.load()
        async let insights: Void? = insights?.load()
        async let history: Void? = history?.load()
        async let badges: Void? = badges?.load()
        async let social: Void = loadSocial()
        _ = await (stats, insights, history, badges, social)
    }

    // MARK: Photo

    /// Loads the picked photo and opens the cropper (feedback round 7).
    private func framePhoto(from item: PhotosPickerItem) async {
        guard let image = await PickedPhoto.image(from: item) else {
            photoError = PhotoServiceError.badImage.errorDescription
            return
        }
        cropRequest = CropRequest(image: image)
    }

    /// Uploads, points the profile at the new photo, then removes the old file.
    private func setPhoto(_ image: UIImage) async {
        isPhotoSaving = true
        defer { isPhotoSaving = false }
        let old = profile.avatarPath
        do {
            let path = try await environment.photos.upload(image, to: .avatars, folder: profile.id)
            let updated = try await environment.profiles.setAvatar(userId: profile.id, path: path)
            session.profileUpdated(updated)
            if let old { await environment.photos.remove(bucket: .avatars, path: old) }
        } catch {
            photoError = (error as? LocalizedError)?.errorDescription ?? "Try again."
        }
    }

    private func removePhoto() async {
        guard let old = profile.avatarPath else { return }
        isPhotoSaving = true
        defer { isPhotoSaving = false }
        do {
            let updated = try await environment.profiles.setAvatar(userId: profile.id, path: nil)
            session.profileUpdated(updated)
            await environment.photos.remove(bucket: .avatars, path: old)
        } catch {
            photoError = error.errorDescription
        }
    }
}

#Preview("Profile") {
    let environment = AppEnvironment.mockSignedIn()
    ProfileView(profile: .sample)
        .previewEnvironment(environment)
        .environment(SessionModel(auth: environment.auth, profiles: environment.profiles, store: environment.store))
        .preferredColorScheme(.dark)
}

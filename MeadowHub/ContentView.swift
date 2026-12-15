//
//  ContentView.swift
//  MeadowHub
//

import SwiftUI

struct ContentView: View {
    @Environment(SessionStore.self) private var session
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        Group {
            switch session.state {
            case .restoring:
                Image("MeadowButterfly")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.Meadow.background.ignoresSafeArea())
            case .signedIn, .signedOut:
                OnboardingNavigation()
            }
        }
        .animation(.default, value: session.state)
    }
}

/// One stack for both states, so "Set up a new Meadow" from Logged in pushes
/// and pops like any other step instead of swapping out the whole screen.
private struct OnboardingNavigation: View {
    @Environment(SessionStore.self) private var session
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        @Bindable var flow = flow

        NavigationStack(path: $flow.path) {
            Group {
                if let user = session.user {
                    HomeView(user: user, session: session)
                        .id(user.id)
                } else {
                    WelcomeView()
                }
            }
            .navigationDestination(for: OnboardingRoute.self, destination: destination)
        }
        .tint(Color.Meadow.textPrimary)
        // Signing out leaves the signed-in pages (Account, …) on the stack, and
        // they draw nothing without a user. Go back to Welcome instead.
        .onChange(of: session.user?.id) { _, id in
            if id == nil { flow.finish() }
        }
        .fullScreenCover(isPresented: $flow.isScannerPresented) {
            ScanMeadowView { token in flow.didScan(registrationToken: token) }
        }
    }

    @ViewBuilder
    private func destination(_ route: OnboardingRoute) -> some View {
        switch route {
        case .loginEmail:
            LoginEmailView()
        case .loginCode(let email, let loginCodeId):
            LoginCodeView(email: email, loginCodeId: loginCodeId)
        case .setupIntro:
            SetupIntroView()
        case .setupEmail:
            SetupEmailView()
        case .setupCode(let email, let activationAuthCodeId):
            SetupCodeView(email: email, activationAuthCodeId: activationAuthCodeId)
        case .planIntro:
            PlanIntroView()
        case .customerInfo:
            CustomerInfoView()
        case .setupDone:
            SetupDoneView()
        case .device:
            DevicePage(session: session)
        case .locate(let device):
            LocatePage(device: device, session: session)
        case .wallpaper(let device):
            WallpaperPage(device: device, session: session)
        case .apps(let device):
            AppsPage(device: device, api: session.api)
        case .locationSharing:
            LocationSharingPage(session: session)
        case .account:
            if let user = session.user {
                AccountPage(user: user, session: session)
            }
        case .membership:
            MembershipPage(session: session)
        case .membershipPlans:
            MembershipPlansPage(session: session)
        case .strava:
            StravaPage(session: session)
        case .notes:
            NotesListPage(store: session.notes)
        case .note(let id):
            NoteDetailPage(noteId: id, store: session.notes)
        case .photos:
            PhotosPage(store: session.photos)
        case .fitness:
            FitnessPage(store: session.fitness)
        case .workout(let id):
            WorkoutDetailPage(id: id, store: session.fitness)
        case .fitnessRoute(let id):
            RouteDetailPage(id: id, store: session.fitness)
        case .contacts:
            ContactsListPage(store: session.contacts)
        case .contact(let id):
            if let contact = session.contacts.item(id: id) {
                ContactEditPage(store: session.contacts, contact: contact)
            } else {
                MeadowErrorText("This contact was deleted.").padding().meadowPageChrome()
            }
        }
    }
}

#Preview {
    ContentView()
        .environment(SessionStore())
        .environment(OnboardingFlow())
}

// LammahPopup.swift
// Task: L5 · Decisions about the date
//
// A pop-up in the middle of the screen, for a decision someone has to make.

import SwiftUI

extension View {
    /// Dims the screen and shows `content` in a card in the middle while `isPresented` is true.
    /// Tapping outside closes it; the screen underneath offers a button to open it again.
    /// Pass `mustAnswer` when only the card's own buttons may close it.
    func lammahPopup<Content: View>(isPresented: Binding<Bool>, mustAnswer: Bool = false,
                                    @ViewBuilder content: @escaping () -> Content) -> some View {
        overlay {
            if isPresented.wrappedValue {
                ZStack {
                    Color.benah.backdrop
                        .ignoresSafeArea()
                        .onTapGesture { if !mustAnswer { isPresented.wrappedValue = false } }
                    ViewThatFits(in: .vertical) {
                        lammahPopupCard(content)
                        ScrollView { lammahPopupCard(content) }
                    }
                    .padding(Space.s24)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: isPresented.wrappedValue)
    }

    private func lammahPopupCard<Content: View>(_ content: () -> Content) -> some View {
        VStack(spacing: Space.s12) { content() }
            .padding(Space.s24)
            .frame(maxWidth: .infinity)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
    }
}

/// The title and explanation at the top of a pop-up.
struct LammahPopupHeader: View {
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: Space.s8) {
            Text(title)
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .multilineTextAlignment(.center)
    }
}

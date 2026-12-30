//
//  SettingsRows.swift
//  Tenra
//
//  Rows of Settings that DesignKit's `UniversalRow(accessory:)` does not draw: one that opens a
//  page of the site or the App Store, one that opens a section and shows a count that needs
//  attention, and a destructive one whose title takes two lines. And how a settings page lays its sections out.
//

import SwiftUI

/// A row that leaves the app for a web page: an arrow in place of the chevron.
struct SettingsLinkRow: View {
    let title: String
    let icon: String
    let url: URL
    var onOpen: () -> Void = {}

    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            onOpen()
            openURL(url)
        } label: {
            UniversalRow(
                leadingIcon: .sfSymbol(icon, color: AppColors.accent, size: AppIconSize.lg),
                title: title
            ) {
                Icon("arrow.up.right", size: AppIconSize.sm)
                    .foregroundStyle(AppColors.Text.secondary)
            }
            .multilineTextAlignment(.leading)
            // The whole row opens the page, not only its text.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRemoveTraits(.isButton)
        .accessibilityAddTraits(.isLink)
        .rowDividerInset(AppIconSize.lg + AppSpacing.md)
    }
}

/// A row that opens a page, with a badge while `count` is above zero and `value` otherwise. One
/// link in both states: a row that changed its shape when the count reached zero would close the
/// page under the person who has just dealt with the last item.
struct SettingsCountRow<Destination: View>: View {
    let title: String
    let icon: String
    var hint: String?
    let count: Int
    var value: String?
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            UniversalRow(
                leadingIcon: .sfSymbol(icon, color: AppColors.accent, size: AppIconSize.lg),
                hint: hint,
                title: title
            ) {
                HStack(spacing: AppSpacing.sm) {
                    if count > 0 {
                        Badge("\(count)")
                    } else if let value {
                        Text(value)
                            .font(AppTypography.body)
                            .foregroundStyle(AppColors.Text.secondary)
                            .lineLimit(1)
                    }
                    DisclosureChevron()
                }
            }
            .multilineTextAlignment(.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowDividerInset(AppIconSize.lg + AppSpacing.md)
    }
}

/// A destructive row with a title too long for one line in some languages: a button centres a
/// text that wraps, and `UniversalRow(accessory: .action)` leaves it so.
struct SettingsDestructiveRow: View {
    let title: String
    let icon: String
    var hint: String?
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            UniversalRow(
                leadingIcon: .sfSymbol(icon, color: AppColors.Status.negative, size: AppIconSize.lg),
                hint: hint,
                title: title,
                titleColor: AppColors.Status.negative
            )
            .multilineTextAlignment(.leading)
            // The whole row is the button, not only its text.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowDividerInset(AppIconSize.lg + AppSpacing.md)
    }
}

/// A settings page: its sections in a column, its title inline.
struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                content
            }
            .screenPadding()
            .padding(.vertical, AppSpacing.md)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension String {
    /// What a settings row says about a switch behind it.
    static func settingsState(_ isOn: Bool) -> String {
        isOn ? String(localized: "settings.value.on") : String(localized: "settings.value.off")
    }
}

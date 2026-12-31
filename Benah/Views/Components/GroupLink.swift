// GroupLink.swift
// Opens one Jam'iya, Lammah or Qattah on top of the page it was tapped on, so Back returns
// to that same page (Home, "See all"…) and not to another tab.

import SwiftUI

struct GroupLink: Hashable {
    let module: Module
    let id: String
}

extension View {
    /// `known`: Jam'iyas the page already has, shown at once instead of the loading shapes.
    func opensGroup(_ link: Binding<GroupLink?>, known: [Jamiya] = []) -> some View {
        navigationDestination(item: link) { link in
            switch link.module {
            case .jamiya: JamiyaDetailView(jamiyaId: link.id, known: known.first { $0.id == link.id })
            case .lammah: LammahDetailView(lammahId: link.id)
            case .qattah: QattahDetailView(qattahId: link.id, title: "Qattah")
            }
        }
    }
}

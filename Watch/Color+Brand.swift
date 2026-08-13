//
//  Color+Brand.swift
//  QuickSet Watch
//
//  Created by Thiago A.M.S. on 15/05/2026.
//

import Foundation
import SwiftUI

extension Color {
    static let brand = Color(red: 40/255, green: 81/255, blue: 247/255)
    static let routineGreen = Color(red: 0/255, green: 215/255, blue: 136/255)   // #00D788
    static let brandYellow = Color(red: 245/255, green: 197/255, blue: 24/255)   // #F5C518
}

extension ShapeStyle where Self == Color {
    static var brand: Color { Color.brand }
    static var routineGreen: Color { Color.routineGreen }
    static var brandYellow: Color { Color.brandYellow }
}

extension Font {
    /// SF Pro Rounded — default Bold for numeric UI (reps, kg, sets, timers, BPM…).
    static func qsNumber(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

extension View {
    /// Apple large title that collapses into the nav bar on scroll.
    /// White title on black chrome so `.tint(.brand)` doesn't turn it blue.
    func qsLargeTitle() -> some View {
        modifier(QSLargeTitleModifier())
    }
}

private struct QSLargeTitleModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .navigationBarTitleDisplayMode(.large)
            .toolbarTitleDisplayMode(.large)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .contentMargins(.top, 32, for: .scrollContent)
        #else
        content
            .navigationBarTitleDisplayMode(.large)
            .toolbarColorScheme(.dark, for: .navigationBar)
        #endif
    }
}

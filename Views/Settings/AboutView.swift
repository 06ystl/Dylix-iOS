import SwiftUI

/// About page alias.
///
/// This used to be the base app's own about page (Minis slogan reworded,
/// links pointing at a placeholder "Dylix" GitHub organisation). The merged
/// app has exactly one about page — DylixAboutView, the same one the root
/// tab's settings show — so this type now simply forwards to it. Keeping the
/// type as an alias means any present or future presentation of `AboutView`
/// lands on the Dylix content instead of reviving a second, divergent page.
struct AboutView: View {
    var body: some View {
        DylixAboutView()
    }
}

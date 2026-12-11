import Foundation
/// A playback speed such as “1.5×”, with the listener's decimal separator (“1,5×” in Greek, Spanish, Italian and French).
func rateLabel(_ rate: Float) -> String {
    let r = (Double(rate) * 100).rounded() / 100
    return r.formatted(.number.precision(.fractionLength(0...2))) + "×"
}

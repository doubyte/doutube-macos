import SwiftUI

// Disambiguate the property wrapper from the SDK 27 State macro when building with Command Line Tools.
typealias ViewState<Value> = SwiftUI.State<Value>

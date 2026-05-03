import Foundation
import Combine

final class AppRuntimeState: ObservableObject {
    @Published var isUsingInMemoryStore = false
    @Published var showStorageWarning = false

    func markUsingInMemoryStore() {
        isUsingInMemoryStore = true
        showStorageWarning = true
    }
}

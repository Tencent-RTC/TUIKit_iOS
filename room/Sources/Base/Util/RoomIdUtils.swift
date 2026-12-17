import AtomicXCore
import Foundation

public func generateRoomID(remainingAttempts: Int = 5, completion: @escaping (String) -> Void) {
    let candidate = String(Int.random(in: 100_000...999_999))
    RoomStore.shared.getRoomInfo(roomID: candidate) { result in
        DispatchQueue.main.async {
            if case .success = result, remainingAttempts > 0 {
                generateRoomID(remainingAttempts: remainingAttempts - 1, completion: completion)
            } else {
                completion(candidate)
            }
        }
    }
}

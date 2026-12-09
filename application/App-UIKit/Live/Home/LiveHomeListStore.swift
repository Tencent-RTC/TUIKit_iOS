import AtomicXCore
import Foundation

/// Keeps this page's request cursor and a projection of SDK results independent of other list consumers.
@MainActor final class LiveHomeListStore {
    enum RequestKind { case refresh, loadMore }

    struct State {
        var liveList: [LiveInfo] = []
        var isLoading = false
        var hasLoaded = false
        var canLoadMore = true
        var errorMessage: String?
        var requestKind: RequestKind?
        var failedRequest: RequestKind?
        var revision = 0
        var refreshRevision = 0
    }

    var onStateChanged: ((State) -> Void)? { didSet { onStateChanged?(state) } }

    private(set) var state = State()
    private let liveListStore: LiveListStore
    private let pageSize = 6
    private var nextCursor = ""
    private var requestID = UUID()
    private var isActive = true

    init(liveListStore: LiveListStore = .shared) { self.liveListStore = liveListStore }

    /// A pushed feed continues from the current list without changing the homepage's cursor or scroll data.
    func makeIndependentCopy() -> LiveHomeListStore {
        let copy = LiveHomeListStore(liveListStore: liveListStore)
        copy.state = state
        copy.state.isLoading = false
        copy.state.errorMessage = nil
        copy.state.requestKind = nil
        copy.state.failedRequest = nil
        copy.nextCursor = nextCursor
        return copy
    }

    func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        if !active {
            // AtomicXCore has no list-request cancellation API; invalidate its eventual UI result instead.
            requestID = UUID()
            state.isLoading = false
            state.requestKind = nil
            notify()
        }
    }

    func refresh() { fetch(cursor: "") }

    func loadMore() {
        guard state.hasLoaded, state.canLoadMore, !nextCursor.isEmpty else { return }
        fetch(cursor: nextCursor)
    }

    private func fetch(cursor: String) {
        guard isActive, !state.isLoading else { return }
        state.isLoading = true
        state.errorMessage = nil
        state.failedRequest = nil
        state.requestKind = cursor.isEmpty ? .refresh : .loadMore
        requestID = UUID()
        let currentRequestID = requestID
        let sdkStore = liveListStore
        notify()

        sdkStore.fetchLiveList(cursor: cursor, count: pageSize) { [weak self] result in
            // SDK updates its shared state before this callback. Capture it immediately, before another consumer.
            let sdkState = sdkStore.state.value
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.complete(result, sdkState: sdkState, cursor: cursor, requestID: currentRequestID)
                }
            } else {
                DispatchQueue.main.async {
                    self?.complete(result, sdkState: sdkState, cursor: cursor, requestID: currentRequestID)
                }
            }
        }
    }

    private func complete(_ result: Result<Void, ErrorInfo>, sdkState: LiveListState, cursor: String, requestID: UUID) {
        guard isActive, self.requestID == requestID else { return }
        state.isLoading = false
        let completedRequest = state.requestKind
        state.requestKind = nil
        switch result {
        case .success:
            if cursor.isEmpty {
                state.liveList = merging(sdkState.liveList, into: [])
                state.refreshRevision += 1
            } else {
                state.liveList = merging(sdkState.liveList, into: state.liveList)
            }
            nextCursor = sdkState.liveListCursor
            state.canLoadMore = !nextCursor.isEmpty
            state.hasLoaded = true
            state.revision += 1
        case .failure(let error):
            state.errorMessage = error.message
            state.failedRequest = completedRequest
        }
        notify()
    }

    private func merging(_ incoming: [LiveInfo], into existing: [LiveInfo]) -> [LiveInfo] {
        var result = existing
        var indexes = Dictionary(uniqueKeysWithValues: result.enumerated().map { ($1.liveID, $0) })
        for live in incoming where !live.liveID.isEmpty {
            if let index = indexes[live.liveID] {
                result[index] = live
            } else {
                indexes[live.liveID] = result.count
                result.append(live)
            }
        }
        return result
    }

    private func notify() { onStateChanged?(state) }
}

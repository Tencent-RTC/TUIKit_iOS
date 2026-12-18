import Foundation
import AtomicXCore
import Combine
import SnapKit
import UIKit

final class CreateGroupConversationViewControllerImpl: RTCBaseView {
    var onConfirm: (([UserPickerItem]) -> Void)?

    private let pickerView = UserPickerView()
    private let searchBar = ContactSearchBarView()
    private let selectionBar = UserPickerSelectionBar()
    private var cancellables = Set<AnyCancellable>()
    private var allItems: [UserPickerItem] = []
    private var currentQuery = ""
    private var currentSelection: [UserPickerItem] = []

    init() {
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func constructViewHierarchy() {
        addSubview(searchBar)
        addSubview(pickerView)
        addSubview(selectionBar)
    }

    public override func activateConstraints() {
        searchBar.snp.makeConstraints {
            $0.top.equalTo(safeAreaLayoutGuide)
            $0.leading.trailing.equalToSuperview()
        }
        selectionBar.snp.makeConstraints { $0.leading.trailing.bottom.equalToSuperview() }
        pickerView.snp.makeConstraints {
            $0.top.equalTo(searchBar.snp.bottom)
            $0.leading.trailing.equalToSuperview()
            $0.bottom.equalTo(selectionBar.snp.top)
        }
    }

    public override func setupViewStyle() {
        backgroundColor = TUIChatKitTheme.colors.listColorDefault
        updateSelectionBar()
    }

    public override func bindInteraction() {
        selectionBar.onConfirm = { [weak self] in
            guard let self, !self.currentSelection.isEmpty else { return }
            self.onConfirm?(self.currentSelection)
        }
        searchBar.onQueryChange = { [weak self] query in
            self?.currentQuery = query
            self?.applyFilter()
        }
        pickerView.onSelectionChanged = { [weak self] selection in
            self?.currentSelection = selection
            self?.updateSelectionBar()
        }
        pickerView.onUserInteraction = { [weak self] in
            self?.searchBar.hideKeyboard()
        }
        subscribeFriendList()
        ContactStore.shared.loadFriends(completion: nil)
    }

    private func subscribeFriendList() {
        ContactStore.shared.state
            .subscribe(StatePublisherSelector(keyPath: \ContactState.friendList))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] friendList in
                self?.allItems = ConversationCreateSupport.userPickerItems(from: friendList)
                self?.applyFilter()
            }
            .store(in: &cancellables)
    }

    private func applyFilter() {
        let keyword = currentQuery.trimmingCharacters(in: .whitespaces)
        let filtered: [UserPickerItem]
        if keyword.isEmpty {
            filtered = allItems
        } else {
            filtered = allItems.filter {
                $0.title.range(of: keyword, options: .caseInsensitive) != nil
                    || $0.userID.range(of: keyword, options: .caseInsensitive) != nil
            }
        }
        pickerView.configure(userList: filtered, maxCount: 0)
    }

    private func updateSelectionBar() {
        selectionBar.update(
            items: currentSelection,
            title: String(format: LocalizedChatString("ConfirmSelectionFormat"), currentSelection.count),
            isEnabled: !currentSelection.isEmpty,
            scrollToNewest: true
        )
    }
}

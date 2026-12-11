import SnapKit
import UIKit

public final class RoomWheelPicker: NSObject {

    public struct Item {
        public let value: String
        public let label: String
        public init(value: String, label: String) {
            self.value = value
            self.label = label
        }
    }

    public struct Column {
        public let items: [Item]
        public let selectedValue: String
        public let flex: CGFloat
        public let suffix: String
        public init(items: [Item], selectedValue: String, flex: CGFloat = 1, suffix: String = "") {
            self.items = items
            self.selectedValue = selectedValue
            self.flex = flex
            self.suffix = suffix
        }
    }

    private final class WheelView: UIPickerView {
        func hideSystemDecorationsLater() {
            DispatchQueue.main.async { [weak self] in self?.hideSystemDecorations() }
        }

        private func hideSystemDecorations() {
            var pending = subviews
            while let view = pending.popLast() {
                pending.append(contentsOf: view.subviews)
                if !(view is UILabel), !containsLabel(view) {
                    view.isHidden = true
                }
            }
        }

        private func containsLabel(_ view: UIView) -> Bool {
            view.subviews.contains { $0 is UILabel || containsLabel($0) }
        }
    }

    public var onConfirm: (([String]) -> Void)?
    private let popup = RoomPopup()
    private let pickerView = WheelView()
    private let titleLabel = UILabel()
    private var columns: [Column] = []
    private var contentWidth = UIScreen.main.bounds.width

    public override init() {
        super.init()
        pickerView.dataSource = self
        pickerView.delegate = self
        popup.dragDismiss = true
        popup.handleAreaHeight = 12
        setupContent()
        RoomKitThemeController.bind(pickerView) { [weak self] in self?.applyTheme() }
    }

    public func show(title: String, columns: [Column], in host: UIView) {
        guard !columns.isEmpty, columns.allSatisfy({ !$0.items.isEmpty }) else { return }
        self.columns = columns
        contentWidth = host.bounds.width > 0 ? host.bounds.width : UIScreen.main.bounds.width
        titleLabel.text = title
        pickerView.reloadAllComponents()
        for (index, column) in columns.enumerated() {
            let selected = column.items.firstIndex { $0.value == column.selectedValue } ?? 0
            pickerView.selectRow(selected, inComponent: index, animated: false)
        }
        popup.show(in: host)
    }

    public func dismiss() { popup.dismiss() }

    private func setupContent() {
        let header = UIView()
        let cancelButton = actionButton(title: RoomKitResources.localizedString("roomkit.common.cancel"), isConfirm: false)
        let confirmButton = actionButton(title: RoomKitResources.localizedString("roomkit.common.confirm"), isConfirm: true)
        cancelButton.addTarget(self, action: #selector(handleCancel), for: .touchUpInside)
        confirmButton.addTarget(self, action: #selector(handleConfirm), for: .touchUpInside)
        titleLabel.font = .systemFont(ofSize: 15, weight: .medium)
        titleLabel.textColor = .roomKitFgPrimary
        titleLabel.textAlignment = .center
        header.addSubview(cancelButton)
        header.addSubview(titleLabel)
        header.addSubview(confirmButton)
        header.snp.makeConstraints { $0.height.equalTo(44) }
        cancelButton.snp.makeConstraints { $0.leading.top.bottom.equalToSuperview() }
        confirmButton.snp.makeConstraints { $0.trailing.top.bottom.equalToSuperview() }
        titleLabel.snp.makeConstraints {
            $0.center.equalToSuperview()
            $0.leading.greaterThanOrEqualTo(cancelButton.snp.trailing)
            $0.trailing.lessThanOrEqualTo(confirmButton.snp.leading)
        }
        let pickerContainer = UIView()
        let selection = UIView()
        selection.backgroundColor = .roomKitBgCanvas
        selection.layer.cornerRadius = 8
        selection.isUserInteractionEnabled = false
        pickerContainer.addSubview(selection)
        pickerContainer.addSubview(pickerView)
        pickerView.snp.makeConstraints { $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 4, left: 0, bottom: 12, right: 0)) }
        selection.snp.makeConstraints {
            $0.centerY.equalTo(pickerView)
            $0.leading.trailing.equalTo(pickerView).inset(12)
            $0.height.equalTo(48)
        }
        pickerContainer.snp.makeConstraints { $0.height.equalTo(256) }
        popup.contentView.addSubview(header)
        popup.contentView.addSubview(pickerContainer)
        header.snp.makeConstraints { $0.top.leading.trailing.equalToSuperview() }
        pickerContainer.snp.makeConstraints { $0.top.equalTo(header.snp.bottom); $0.leading.trailing.bottom.equalToSuperview() }
    }

    @objc private func applyTheme() {
        RoomKitThemeController.performUpdate(in: popup) {
            for component in 0..<pickerView.numberOfComponents {
                for row in 0..<pickerView.numberOfRows(inComponent: component) {
                    styleRow(row, inComponent: component, on: pickerView)
                }
            }
        }
    }

    private func actionButton(title: String, isConfirm: Bool) -> UIButton {
        let button = UIButton(type: .custom)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 13, weight: isConfirm ? .medium : .regular)
        button.setTitleColor(isConfirm ? .roomKitAccent : .roomKitFgSecondary, for: .normal)
        button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        return button
    }

    @objc private func handleCancel() { popup.dismiss() }

    @objc private func handleConfirm() {
        let values = columns.enumerated().map { index, column in
            column.items[pickerView.selectedRow(inComponent: index)].value
        }
        popup.dismiss()
        onConfirm?(values)
    }
}

extension RoomWheelPicker: UIPickerViewDataSource, UIPickerViewDelegate {

    public func numberOfComponents(in pickerView: UIPickerView) -> Int { columns.count }

    public func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        columns[component].items.count
    }

    public func pickerView(_ pickerView: UIPickerView, widthForComponent component: Int) -> CGFloat {
        let total = columns.reduce(CGFloat(0)) { $0 + $1.flex }
        return max(0, (contentWidth - 24) * columns[component].flex / total)
    }

    public func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat { 48 }

    public func pickerView(_ pickerView: UIPickerView, viewForRow row: Int, forComponent component: Int, reusing view: UIView?) -> UIView {
        let label = (view as? UILabel) ?? UILabel()
        label.textAlignment = .center
        let isSelected = pickerView.selectedRow(inComponent: component) == row
        label.attributedText = rowText(row, inComponent: component, isSelected: isSelected)
        label.alpha = isSelected ? 1 : 0.38
        (pickerView as? WheelView)?.hideSystemDecorationsLater()
        return label
    }

    public func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        for index in 0..<columns[component].items.count {
            styleRow(index, inComponent: component, on: pickerView)
        }
    }

    private func styleRow(_ row: Int, inComponent component: Int, on pickerView: UIPickerView) {
        guard let label = pickerView.view(forRow: row, forComponent: component) as? UILabel else { return }
        let isSelected = pickerView.selectedRow(inComponent: component) == row
        label.attributedText = rowText(row, inComponent: component, isSelected: isSelected)
        label.alpha = isSelected ? 1 : 0.38
    }

    private func rowText(_ row: Int, inComponent component: Int, isSelected: Bool) -> NSAttributedString {
        let column = columns[component]
        let text = NSMutableAttributedString(
            string: column.items[row].label,
            attributes: [
                .font: UIFont.systemFont(ofSize: 15, weight: isSelected ? .medium : .regular),
                .foregroundColor: UIColor.roomKitFgPrimary,
            ])
        if isSelected, !column.suffix.isEmpty {
            text.append(NSAttributedString(
                string: column.suffix,
                attributes: [.font: UIFont.systemFont(ofSize: 13), .foregroundColor: UIColor.roomKitFgPrimary]))
        }
        return text
    }
}

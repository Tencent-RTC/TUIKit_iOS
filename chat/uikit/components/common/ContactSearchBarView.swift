import Foundation
import UIKit
import SnapKit

public final class ContactSearchBarView: UIView {
    public var onQueryChange: ((String) -> Void)?

    public var onSubmit: (() -> Void)?

    public var currentText: String {
        return textField.text ?? ""
    }

    public var placeholder: String = LocalizedChatString("Search") {
        didSet { applyPlaceholder() }
    }

    public var containerInsets = UIEdgeInsets(
        top: CGFloat(SpacingScheme.smallSpacing),
        left: CGFloat(SpacingScheme.smallSpacing),
        bottom: CGFloat(SpacingScheme.smallSpacing),
        right: CGFloat(SpacingScheme.smallSpacing)
    ) {
        didSet {
            inputContainer.snp.remakeConstraints { make in
                make.edges.equalToSuperview().inset(containerInsets)
                make.height.equalTo(Self.inputHeight)
            }
        }
    }

    private static let inputHeight: CGFloat = MetricsScheme.searchBarH

    private static let inputCornerRadius: CGFloat = MetricsScheme.searchBarRadius

    private static let searchIconSize: CGFloat = 18

    private static let searchIconLeading: CGFloat = CGFloat(SpacingScheme.iconIconSpacing)

    private static let textHorizontalPadding: CGFloat = 36

    private static let clearButtonSize: CGFloat = 16

    private static let clearButtonTrailing: CGFloat = 10

    private static let debounceInterval: TimeInterval = 0.3

    private let inputContainer = TouchTargetContainerView()

    private let searchIconView = UIImageView()

    private let textField = UITextField()

    private let clearButton: ExpandedHitButton = {
        let button = ExpandedHitButton(type: .custom)
        button.hitAreaExpansion = 0
        button.minimumHitSize = TouchTargetContainerView.minimumTargetSize
        return button
    }()

    private var debounceWorkItem: DispatchWorkItem?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        constructViewHierarchy()
        activateConstraints()
        bindInteraction()
        setupViewStyle()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func hideKeyboard() {
        textField.resignFirstResponder()
    }

    public func showKeyboard() {
        textField.becomeFirstResponder()
    }

    public func clearQuery() {
        handleClearTapped()
    }

    private func constructViewHierarchy() {
        addSubview(inputContainer)
        inputContainer.addSubview(searchIconView)
        inputContainer.addSubview(textField)
        inputContainer.addSubview(clearButton)
        inputContainer.controls = [clearButton]
    }

    private func activateConstraints() {
        inputContainer.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(containerInsets)
            make.height.equalTo(Self.inputHeight)
        }
        searchIconView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.searchIconLeading)
            make.centerY.equalToSuperview()
            make.width.equalTo(Self.searchIconSize)
            make.height.equalTo(Self.searchIconSize)
        }
        textField.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(
                top: 0,
                left: Self.textHorizontalPadding,
                bottom: 0,
                right: Self.textHorizontalPadding
            ))
        }
        clearButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-Self.clearButtonTrailing)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(Self.clearButtonSize)
        }
    }

    private func bindInteraction() {
        textField.delegate = self
        textField.addTarget(self, action: #selector(textDidChange), for: .editingChanged)
        clearButton.addTarget(self, action: #selector(handleClearTapped), for: .touchUpInside)
    }

    private func setupViewStyle() {
        let colors = TUIChatKitTheme.colors
        backgroundColor = colors.bgColorDefault
        inputContainer.backgroundColor = colors.bgColorInput
        inputContainer.layer.cornerRadius = Self.inputCornerRadius

        searchIconView.image = AtomicXChatResources.image(named:"contact_search")
        searchIconView.tintColor = colors.textColorTertiary
        searchIconView.contentMode = .scaleAspectFit

        textField.font = FontScheme.fontSubBody
        textField.textColor = colors.textColorPrimary
        textField.textAlignment = LanguageHelper.isRTL ? .right : .left
        applyPlaceholder()
        textField.clearButtonMode = .never
        textField.returnKeyType = .search

        clearButton.setImage(AtomicXChatResources.image(named:"contact_search_clear"), for: .normal)
        clearButton.tintColor = colors.textColorPrimary
        clearButton.isHidden = true
    }

    @objc private func textDidChange() {
        let text = textField.text ?? ""
        clearButton.isHidden = text.isEmpty
        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.onQueryChange?(text)
        }
        debounceWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.debounceInterval, execute: workItem)
    }

    @objc private func handleClearTapped() {
        textField.text = ""
        clearButton.isHidden = true
        debounceWorkItem?.cancel()
        onQueryChange?("")
    }

    private func applyPlaceholder() {
        textField.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: TUIChatKitTheme.colors.textColorTertiary]
        )
    }
}

extension ContactSearchBarView: UITextFieldDelegate {

    public func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        onSubmit?()
        return true
    }
}
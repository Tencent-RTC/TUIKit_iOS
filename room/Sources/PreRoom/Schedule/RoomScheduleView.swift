import AtomicXCore
import Combine
import SnapKit
import UIKit

final class RoomScheduleView: UIView {

    weak var routerContext: RouterContext?
    var onCreated: ((String) -> Void)?
    private let roomID: String
    private let isEditMode: Bool
    private let presetRoomName: String?
    var isShowDetailPage = true
    private let navigation = RoomNavigationBar()
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let nameInput = UITextField()
    private let startTimeLabel = UILabel()
    private let durationLabel = UILabel()
    private let timeZoneLabel = UILabel()
    private let membersControl = UIControl()
    private let membersPlaceholder = UILabel()
    private let membersCountLabel = UILabel()
    private let memberAvatarStack = UIStackView()
    private let securityCard = UIStackView()
    private let deviceOptionsCard = UIStackView()
    private let passwordSwitch = UISwitch()
    private let passwordRow = UIStackView()
    private let passwordInput = UITextField()
    private let microphoneSwitch = UISwitch()
    private let cameraSwitch = UISwitch()
    private let submitButton = UIButton(type: .custom)
    private let wheelPicker = RoomWheelPicker()
    private let userPicker = RoomUserPicker()

    private var cancellableSet = Set<AnyCancellable>()
    private var editingRoomInfo: RoomInfo?
    private var startTime = Date()
    private var durationMinutes = 60
    private var timeZoneValue = "UTC+08:00"
    private var attendees: [RoomUser] = []
    private var originalAttendeeIDs = Set<String>()
    private var isLoadingRoomInfo = false
    private var isLoadingAttendees = false

    init(roomID: String, isEditMode: Bool, presetRoomName: String? = nil) {
        self.roomID = roomID
        self.isEditMode = isEditMode
        self.presetRoomName = presetRoomName
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
        resetForm()
        setupStoreBindings()
        if isEditMode { loadRoomInfo() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            RoomKitThemeController.unregister(self)
            wheelPicker.dismiss()
            userPicker.dismiss()
            return
        }
        RoomKitThemeController.register(self) { [weak self] in self?.applyTheme() }
        applyTheme()
        setupStoreBindings()
        if isEditMode && editingRoomInfo == nil { loadRoomInfo() }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        applyTheme()
    }

    private func setupViews() {
        addSubview(navigation)
        addSubview(scrollView)
        addSubview(submitButton)
        scrollView.addSubview(contentStack)
        let formCard = makeCard()
        formCard.addArrangedSubview(makeInputRow(title: RoomKitResources.localizedString("roomkit.pre_room_meeting_name"), input: nameInput, placeholder: RoomKitResources.localizedString("roomkit.schedule_topic_placeholder")))
        formCard.addArrangedSubview(makeValueRow(title: RoomKitResources.localizedString("roomkit.schedule_start_time"), valueLabel: startTimeLabel, action: #selector(showStartTimePicker)))
        formCard.addArrangedSubview(makeValueRow(title: RoomKitResources.localizedString("roomkit.schedule_duration"), valueLabel: durationLabel, action: #selector(showDurationPicker)))
        formCard.addArrangedSubview(makeValueRow(title: RoomKitResources.localizedString("roomkit.schedule_timezone"), valueLabel: timeZoneLabel, action: #selector(showTimeZonePicker)))
        formCard.addArrangedSubview(makeMembersRow())
        let passwordToggleRow = makeSwitchRow(title: RoomKitResources.localizedString("roomkit.schedule_room_password"), toggle: passwordSwitch)
        passwordRow.axis = .horizontal
        passwordRow.alignment = .center
        passwordRow.spacing = 16
        let passwordTitle = makeTitleLabel(RoomKitResources.localizedString("roomkit.schedule_password"))
        passwordTitle.snp.makeConstraints { $0.width.equalTo(88) }
        passwordRow.addArrangedSubview(passwordTitle)
        passwordRow.addArrangedSubview(passwordInput)
        passwordRow.snp.makeConstraints { $0.height.equalTo(48) }
        securityCard.addArrangedSubview(passwordToggleRow)
        securityCard.addArrangedSubview(passwordRow)
        deviceOptionsCard.addArrangedSubview(makeSwitchRow(title: RoomKitResources.localizedString("roomkit.schedule_option_mute_all"), toggle: microphoneSwitch))
        deviceOptionsCard.addArrangedSubview(makeSwitchRow(title: RoomKitResources.localizedString("roomkit.schedule_mute_video"), toggle: cameraSwitch))
        [formCard, securityCard, deviceOptionsCard].forEach(contentStack.addArrangedSubview)
    }

    private func setupConstraints() {
        submitButton.snp.makeConstraints {
            $0.leading.trailing.equalToSuperview().inset(16)
            $0.bottom.equalTo(safeAreaLayoutGuide).offset(-20)
            $0.height.equalTo(48)
        }
        scrollView.snp.makeConstraints {
            $0.top.equalTo(navigation.snp.bottom)
            $0.leading.trailing.equalToSuperview()
            $0.bottom.equalTo(submitButton.snp.top).offset(-8)
        }
        contentStack.snp.makeConstraints {
            $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 12, left: 16, bottom: 16, right: 16))
            $0.width.equalTo(scrollView).offset(-32)
        }
    }

    private func setupStyles() {
        backgroundColor = .roomKitBgCanvas
        scrollView.showsVerticalScrollIndicator = false
        scrollView.delaysContentTouches = false
        scrollView.keyboardDismissMode = .onDrag
        contentStack.axis = .vertical
        contentStack.spacing = 12
        [securityCard, deviceOptionsCard].forEach { configureCard($0) }
        nameInput.textAlignment = .right
        nameInput.font = .systemFont(ofSize: 15)
        nameInput.textColor = .roomKitFgSecondary
        nameInput.returnKeyType = .done
        nameInput.delegate = self
        nameInput.addTarget(self, action: #selector(handleNameChanged), for: .editingChanged)
        passwordInput.textAlignment = .right
        passwordInput.font = .systemFont(ofSize: 15)
        passwordInput.textColor = .roomKitFgSecondary
        passwordInput.keyboardType = .numberPad
        passwordInput.attributedPlaceholder = NSAttributedString(
            string: RoomKitResources.localizedString("roomkit.schedule_password_hint"),
            attributes: [.foregroundColor: UIColor.roomKitFgTertiary])
        passwordInput.addTarget(self, action: #selector(handlePasswordChanged), for: .editingChanged)
        [passwordSwitch, microphoneSwitch, cameraSwitch].forEach {
            $0.onTintColor = .roomKitAccent
            $0.transform = CGAffineTransform(scaleX: 0.78, y: 0.78)
            $0.addTarget(self, action: #selector(handleSwitchChanged), for: .valueChanged)
        }
        submitButton.titleLabel?.font = .systemFont(ofSize: 15)
        submitButton.setTitleColor(.roomKitFgOnAccent, for: .normal)
        submitButton.backgroundColor = .roomKitAccent
        submitButton.layer.cornerRadius = 12
        submitButton.addTarget(self, action: #selector(submit), for: .touchUpInside)
        navigation.backButton.addTarget(self, action: #selector(back), for: .touchUpInside)
        passwordSwitch.addTarget(self, action: #selector(handlePasswordSwitch), for: .valueChanged)
        userPicker.onConfirm = { [weak self] users in
            guard let self else { return }
            let localID = self.localUserID()
            self.attendees = users.filter { $0.userID != localID }
            self.updateMembers()
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleBackgroundTap))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        addGestureRecognizer(tap)
    }

    private func setupBindings() {
        navigation.title = RoomKitResources.localizedString(
            isEditMode ? "roomkit.pre_room_edit_meeting_info" : "roomkit.schedule_title")
        submitButton.setTitle(RoomKitResources.localizedString(
            isEditMode ? "roomkit.pre_room_save_meeting" : "roomkit.schedule_title"), for: .normal)
    }

    private func applyTheme() {
        RoomKitThemeController.apply(to: self)
        RoomKitThemeController.performUpdate(in: self) {
            backgroundColor = .roomKitBgCanvas
            nameInput.textColor = .roomKitFgSecondary
            passwordInput.textColor = .roomKitFgSecondary
            let namePlaceholder = nameInput.attributedPlaceholder?.string
                ?? RoomKitResources.localizedString("roomkit.schedule_topic_placeholder")
            nameInput.attributedPlaceholder = NSAttributedString(
                string: namePlaceholder,
                attributes: [.foregroundColor: UIColor.roomKitFgTertiary]
            )
            let passwordPlaceholder = passwordInput.attributedPlaceholder?.string
                ?? RoomKitResources.localizedString("roomkit.schedule_password_hint")
            passwordInput.attributedPlaceholder = NSAttributedString(
                string: passwordPlaceholder,
                attributes: [.foregroundColor: UIColor.roomKitFgTertiary]
            )
            [passwordSwitch, microphoneSwitch, cameraSwitch].forEach { $0.applyRoomKitStyle() }
            submitButton.backgroundColor = .roomKitAccent
            submitButton.setTitleColor(.roomKitFgOnAccent, for: .normal)
        }
        RoomKitThemeController.applyToHierarchy(self)
    }

    private func setupStoreBindings() {
        RoomStore.shared.roomEventPublisher.sink { [weak self] event in
            guard let self else { return }
            switch event {
            case .onScheduledRoomCancelled, .onRemovedFromScheduledRoom:
                RoomToast.show(RoomKitResources.localizedString("roomkit.schedule_meeting_cancelled"))
                self.routerContext?.navigationController?.popToRootViewController(animated: true)
            default:
                break
            }
        }.store(in: &cancellableSet)
        RoomStore.shared.state.subscribe(
            StatePublisherSelector(keyPath: \RoomState.scheduledRoomList)
        ).sink { [weak self] list in
            guard let self, self.editingRoomInfo == nil, self.isEditMode,
                  let info = list.first(where: { $0.roomID == self.roomID }) else { return }
            self.fillFromRoomInfo(info)
        }.store(in: &cancellableSet)
    }

    private func makeCard() -> UIStackView {
        let card = UIStackView()
        configureCard(card)
        return card
    }

    private func configureCard(_ card: UIStackView) {
        card.axis = .vertical
        card.backgroundColor = .roomKitBgSurface
        card.layer.cornerRadius = 12
        card.layoutMargins = UIEdgeInsets(top: 4, left: 16, bottom: 4, right: 16)
        card.isLayoutMarginsRelativeArrangement = true
    }

    private func makeTitleLabel(_ title: String) -> UILabel {
        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 15)
        label.textColor = .roomKitFgPrimary
        return label
    }

    private func makeInputRow(title: String, input: UITextField, placeholder: String) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 16
        let titleLabel = makeTitleLabel(title)
        titleLabel.snp.makeConstraints { $0.width.equalTo(88) }
        input.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: UIColor.roomKitFgTertiary])
        row.addArrangedSubview(titleLabel)
        row.addArrangedSubview(input)
        row.snp.makeConstraints { $0.height.equalTo(56) }
        return row
    }

    private func makeValueRow(title: String, valueLabel: UILabel, action: Selector) -> UIControl {
        let control = UIControl()
        let titleLabel = makeTitleLabel(title)
        valueLabel.font = .systemFont(ofSize: 15)
        valueLabel.textColor = .roomKitFgSecondary
        valueLabel.textAlignment = .right
        valueLabel.lineBreakMode = .byTruncatingTail
        let chevron = UIImageView(image: RoomKitResources.image(named: "roomkit_icon_chevron_right_tertiary"))
        [titleLabel, valueLabel, chevron].forEach(control.addSubview)
        titleLabel.snp.makeConstraints { $0.leading.centerY.equalToSuperview(); $0.width.equalTo(88) }
        valueLabel.snp.makeConstraints {
            $0.leading.equalTo(titleLabel.snp.trailing).offset(16).priority(.high)
            $0.trailing.equalTo(chevron.snp.leading).offset(-4)
            $0.centerY.equalToSuperview()
        }
        chevron.snp.makeConstraints { $0.trailing.centerY.equalToSuperview(); $0.size.equalTo(16) }
        control.snp.makeConstraints { $0.height.equalTo(56) }
        control.addTarget(self, action: action, for: .touchUpInside)
        return control
    }

    private func makeSwitchRow(title: String, toggle: UISwitch) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.alignment = .center
        row.addArrangedSubview(makeTitleLabel(title))
        row.addArrangedSubview(toggle)
        row.snp.makeConstraints { $0.height.equalTo(56) }
        return row
    }

    private func makeMembersRow() -> UIControl {
        let titleLabel = makeTitleLabel(RoomKitResources.localizedString("roomkit.schedule_participants"))
        membersPlaceholder.text = RoomKitResources.localizedString("roomkit.pre_room_add_member")
        membersPlaceholder.font = .systemFont(ofSize: 15)
        membersPlaceholder.textColor = .roomKitFgTertiary
        membersCountLabel.font = .systemFont(ofSize: 15)
        membersCountLabel.textColor = .roomKitFgSecondary
        membersPlaceholder.textAlignment = .right
        membersPlaceholder.lineBreakMode = .byTruncatingTail
        membersCountLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        memberAvatarStack.axis = .horizontal
        memberAvatarStack.spacing = -6
        let valueStack = UIStackView(arrangedSubviews: [UIView(), membersPlaceholder, memberAvatarStack, membersCountLabel])
        valueStack.isUserInteractionEnabled = false
        valueStack.axis = .horizontal
        valueStack.alignment = .center
        valueStack.spacing = 4
        let chevron = UIImageView(image: RoomKitResources.image(named: "roomkit_icon_chevron_right_tertiary"))
        [titleLabel, valueStack, chevron].forEach(membersControl.addSubview)
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleLabel.snp.makeConstraints { $0.leading.centerY.equalToSuperview(); $0.width.equalTo(88) }
        valueStack.snp.makeConstraints {
            $0.leading.equalTo(titleLabel.snp.trailing).offset(16).priority(.high)
            $0.trailing.equalTo(chevron.snp.leading).offset(-4)
            $0.centerY.equalToSuperview()
        }
        chevron.snp.makeConstraints { $0.trailing.centerY.equalToSuperview(); $0.size.equalTo(16) }
        membersControl.snp.makeConstraints { $0.height.equalTo(56) }
        membersControl.addTarget(self, action: #selector(showUserPicker), for: .touchUpInside)
        return membersControl
    }

    private func resetForm() {
        startTime = RoomScheduleUtil.defaultStartTime()
        timeZoneValue = RoomScheduleUtil.currentTimeZoneValue()
        nameInput.text = defaultRoomName()
        passwordRow.isHidden = true
        passwordRow.snp.updateConstraints { $0.height.equalTo(0) }
        securityCard.isHidden = isEditMode
        deviceOptionsCard.isHidden = isEditMode
        submitButton.isEnabled = !isEditMode
        updateForm()
    }

    private func loadRoomInfo() {
        guard !isLoadingRoomInfo else { return }
        isLoadingRoomInfo = true
        RoomStore.shared.getRoomInfo(roomID: roomID) { [weak self] result in
            guard let self else { return }
            self.isLoadingRoomInfo = false
            switch result {
            case .success(let info): self.fillFromRoomInfo(info)
            case .failure(let error): ErrorLocalized.showError(code: error.code, message: error.message)
            }
        }
    }

    private func fillFromRoomInfo(_ info: RoomInfo) {
        guard editingRoomInfo == nil else { return }
        editingRoomInfo = info
        nameInput.text = String(info.roomName.prefix(15))
        startTime = Date(timeIntervalSince1970: TimeInterval(info.scheduledStartTime))
        durationMinutes = RoomScheduleUtil.durationMinutes(startSeconds: info.scheduledStartTime, endSeconds: info.scheduledEndTime)
        timeZoneValue = RoomScheduleUtil.currentTimeZoneValue(date: startTime)
        attendees = info.scheduleAttendees.filter { $0.userID != localUserID() }
        originalAttendeeIDs = Set(info.scheduleAttendees.map { $0.userID })
        isLoadingAttendees = true
        membersControl.isEnabled = false
        submitButton.isEnabled = false
        updateForm()
        loadAttendees()
    }

    private func loadAttendees() {
        RoomStore.shared.getScheduledAttendees(roomID: roomID, cursor: nil) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success((let users, _)):
                self.attendees = users.filter { $0.userID != self.localUserID() }
                self.originalAttendeeIDs = Set(users.map { $0.userID })
                self.finishAttendeesLoading()
                self.updateMembers()
            case .failure(let error):
                self.finishAttendeesLoading()
                ErrorLocalized.showError(code: error.code, message: error.message)
            }
        }
    }

    private func finishAttendeesLoading() {
        isLoadingAttendees = false
        membersControl.isEnabled = true
        submitButton.isEnabled = true
    }

    private func updateForm() {
        startTimeLabel.text = RoomScheduleUtil.formatDateTime(startTime, timeZone: RoomScheduleUtil.timeZone(timeZoneValue))
        durationLabel.text = RoomScheduleUtil.formatDuration(durationMinutes)
        timeZoneLabel.text = RoomScheduleUtil.formatTimeZone(timeZoneValue)
        updateMembers()
    }

    private func updateMembers() {
        let hasAttendees = !attendees.isEmpty
        membersPlaceholder.isHidden = hasAttendees
        memberAvatarStack.isHidden = !hasAttendees
        membersCountLabel.isHidden = !hasAttendees
        guard hasAttendees else { return }
        let allMembers = [LoginStore.shared.state.value.loginUserInfo?.roomUser ?? RoomUser()] + attendees
        memberAvatarStack.setAvatars(Array(allMembers.prefix(3)), size: 24)
        let key = allMembers.count > 3 ? "roomkit.schedule_members_more" : "roomkit.schedule_members_count"
        membersCountLabel.text = RoomKitResources.localizedFormat(key, String(allMembers.count))
    }

    @objc private func showStartTimePicker() {
        let currentDate = RoomScheduleUtil.dateValue(startTime, timeZone: RoomScheduleUtil.timeZone(timeZoneValue))
        let dates = Array(Set(RoomScheduleUtil.dateOptions(timeZone: RoomScheduleUtil.timeZone(timeZoneValue)) + [currentDate])).sorted()
        let current = RoomScheduleUtil.hourAndMinute(startTime, timeZoneValue: timeZoneValue)
        let columns = [
            RoomWheelPicker.Column(items: dates.map {
                RoomWheelPicker.Item(value: $0, label: RoomScheduleUtil.formatPickerDate($0, timeZoneValue: timeZoneValue))
            }, selectedValue: currentDate, flex: 1.45),
            RoomWheelPicker.Column(items: (0..<24).map {
                RoomWheelPicker.Item(value: String($0), label: String(format: "%02d", $0))
            }, selectedValue: String(current.hour), flex: 0.7, suffix: RoomKitResources.localizedString("roomkit.schedule_hour_unit")),
            RoomWheelPicker.Column(items: stride(from: 0, through: 55, by: 5).map {
                RoomWheelPicker.Item(value: String($0), label: String(format: "%02d", $0))
            }, selectedValue: String(current.minute / 5 * 5), flex: 0.7, suffix: RoomKitResources.localizedString("roomkit.schedule_minute_unit")),
        ]
        wheelPicker.onConfirm = { [weak self] values in
            guard let self else { return }
            let picked = RoomScheduleUtil.date(values[0], hour: Int(values[1]) ?? 0, minute: Int(values[2]) ?? 0, timeZoneValue: self.timeZoneValue)
            guard picked > Date() else {
                RoomToast.show(RoomKitResources.localizedString("roomkit.schedule_start_before_now"))
                return
            }
            self.startTime = picked
            self.updateForm()
        }
        wheelPicker.show(title: RoomKitResources.localizedString("roomkit.schedule_start_time"), columns: columns, in: self)
    }

    @objc private func showDurationPicker() {
        let options = Array(Set(RoomScheduleUtil.durationOptions + [durationMinutes])).sorted()
        let column = RoomWheelPicker.Column(items: options.map {
            RoomWheelPicker.Item(value: String($0), label: RoomScheduleUtil.formatDuration($0))
        }, selectedValue: String(durationMinutes))
        wheelPicker.onConfirm = { [weak self] values in
            self?.durationMinutes = Int(values[0]) ?? 60
            self?.updateForm()
        }
        wheelPicker.show(title: RoomKitResources.localizedString("roomkit.schedule_duration"), columns: [column], in: self)
    }

    @objc private func showTimeZonePicker() {
        let values = RoomScheduleUtil.timeZones.contains(timeZoneValue) ? RoomScheduleUtil.timeZones : RoomScheduleUtil.timeZones + [timeZoneValue]
        let column = RoomWheelPicker.Column(items: values.map {
            RoomWheelPicker.Item(value: $0, label: RoomScheduleUtil.formatTimeZone($0))
        }, selectedValue: timeZoneValue)
        wheelPicker.onConfirm = { [weak self] selected in
            guard let self else { return }
            let date = RoomScheduleUtil.dateValue(self.startTime, timeZone: RoomScheduleUtil.timeZone(self.timeZoneValue))
            let wallClock = RoomScheduleUtil.hourAndMinute(self.startTime, timeZoneValue: self.timeZoneValue)
            self.timeZoneValue = selected[0]
            self.startTime = RoomScheduleUtil.date(date, hour: wallClock.hour, minute: wallClock.minute, timeZoneValue: self.timeZoneValue)
            self.updateForm()
        }
        wheelPicker.show(title: RoomKitResources.localizedString("roomkit.schedule_timezone"), columns: [column], in: self)
    }

    @objc private func showUserPicker() { userPicker.show(attendees: attendees, in: self) }

    @objc private func handlePasswordSwitch() {
        passwordRow.isHidden = !passwordSwitch.isOn
        passwordRow.snp.updateConstraints { $0.height.equalTo(passwordSwitch.isOn ? 48 : 0) }
        if !passwordSwitch.isOn {
            passwordInput.text = ""
        } else if passwordInput.text?.isEmpty != false {
            passwordInput.text = String(Int.random(in: 100_000...999_999))
        }
    }

    @objc private func handleSwitchChanged() { endEditing(true) }

    @objc private func handleNameChanged() {
        guard let text = nameInput.text else { return }
        let filtered = String(text.filter { !$0.isWhitespace }.prefix(15))
        if text != filtered { nameInput.text = filtered }
    }

    @objc private func handlePasswordChanged() {
        let digits = passwordInput.text?.filter { $0.isNumber } ?? ""
        passwordInput.text = String(digits.prefix(6))
    }

    @objc private func submit() {
        let roomName = nameInput.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? nameInput.text!.trimmingCharacters(in: .whitespacesAndNewlines) : defaultRoomName()
        let password = passwordSwitch.isOn ? passwordInput.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" : ""
        if passwordSwitch.isOn && password.count != 6 {
            RoomToast.show(RoomKitResources.localizedString("roomkit.schedule_password_hint"))
            return
        }
        guard startTime > Date() else {
            RoomToast.show(RoomKitResources.localizedString("roomkit.schedule_start_before_now"))
            return
        }
        if !isEditMode {
            createRoom(roomName: roomName, password: password)
            return
        }
        guard let original = editingRoomInfo else { return }
        if original.roomStatus == .running { return }
        updateRoom(roomName: roomName, original: original)
    }

    private func createRoom(roomName: String, password: String) {
        submitButton.isEnabled = false
        let options = buildOptions(roomName: roomName, password: password)
        generateRoomID { [weak self] createdRoomID in
            self?.scheduleRoom(createdRoomID: createdRoomID, options: options)
        }
    }

    private func scheduleRoom(createdRoomID: String, options: ScheduleRoomOptions) {
        RoomStore.shared.scheduleRoom(roomID: createdRoomID, options: options) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                if self.isShowDetailPage {
                    let detail = RoomScheduleDetailViewController(
                        roomID: createdRoomID, roomInfo: self.createdRoomInfo(options: options))
                    if let navigation = self.routerContext?.navigationController {
                        navigation.popViewController(animated: false)
                        navigation.pushViewController(detail, animated: true)
                    } else {
                        self.routerContext?.push(detail, animated: true)
                    }
                } else {
                    self.onCreated?(createdRoomID)
                    self.routerContext?.pop(animated: true)
                }
            case .failure(let error): self.handleSubmitFailure(error)
            }
        }
    }

    private func updateRoom(roomName: String, original: RoomInfo) {
        submitButton.isEnabled = false
        let options = buildOptions(roomName: roomName, password: "")
        let flags = RoomScheduleUtil.modifyFlags(
            original: original, roomName: roomName,
            startTime: options.scheduleStartTime, endTime: options.scheduleEndTime)
        let updatedIDs = Set(attendees.map { $0.userID })
        let toAdd = Array(updatedIDs.subtracting(originalAttendeeIDs))
        let toRemove = Array(originalAttendeeIDs.subtracting(updatedIDs).subtracting([localUserID()]))
        if flags.isEmpty && toAdd.isEmpty && toRemove.isEmpty {
            routerContext?.pop(animated: true)
            return
        }
        submitUpdate(options: options, flags: flags, toAdd: toAdd, toRemove: toRemove)
    }

    private func submitUpdate(options: ScheduleRoomOptions, flags: ScheduleRoomOptions.ModifyFlag, toAdd: [String], toRemove: [String]) {
        guard !flags.isEmpty else {
            submitAddAttendees(toAdd: toAdd, toRemove: toRemove)
            return
        }
        RoomStore.shared.updateScheduledRoom(roomID: roomID, options: options, modifyFlag: flags) { [weak self] result in
            switch result {
            case .success: self?.submitAddAttendees(toAdd: toAdd, toRemove: toRemove)
            case .failure(let error): self?.handleSubmitFailure(error)
            }
        }
    }

    private func submitAddAttendees(toAdd: [String], toRemove: [String]) {
        guard !toAdd.isEmpty else {
            submitRemoveAttendees(toRemove: toRemove)
            return
        }
        RoomStore.shared.addScheduledAttendees(roomID: roomID, userIDList: toAdd) { [weak self] result in
            switch result {
            case .success: self?.submitRemoveAttendees(toRemove: toRemove)
            case .failure(let error): self?.handleSubmitFailure(error)
            }
        }
    }

    private func submitRemoveAttendees(toRemove: [String]) {
        guard !toRemove.isEmpty else {
            finishUpdate()
            return
        }
        RoomStore.shared.removeScheduledAttendees(roomID: roomID, userIDList: toRemove) { [weak self] result in
            switch result {
            case .success: self?.finishUpdate()
            case .failure(let error): self?.handleSubmitFailure(error)
            }
        }
    }

    private func finishUpdate() {
        RoomToast.show(RoomKitResources.localizedString("roomkit.pre_room_edit_meeting_success"))
        routerContext?.pop(animated: true)
    }

    private func handleSubmitFailure(_ error: ErrorInfo) {
        submitButton.isEnabled = true
        ErrorLocalized.showError(code: error.code, message: error.message)
    }

    private func createdRoomInfo(options: ScheduleRoomOptions) -> RoomInfo {
        var info = RoomInfo()
        info.roomName = options.roomName
        info.roomOwner = LoginStore.shared.state.value.loginUserInfo?.roomUser ?? RoomUser()
        info.scheduledStartTime = options.scheduleStartTime
        info.scheduledEndTime = options.scheduleEndTime
        info.password = options.password.isEmpty ? nil : options.password
        info.scheduleAttendees = attendees
        info.isAllMicrophoneDisabled = options.isAllMicrophoneDisabled
        info.isAllCameraDisabled = options.isAllCameraDisabled
        return info
    }

    private func buildOptions(roomName: String, password: String) -> ScheduleRoomOptions {
        var options = ScheduleRoomOptions()
        options.roomName = roomName
        options.password = password
        options.scheduleStartTime = Int(startTime.timeIntervalSince1970)
        options.scheduleEndTime = options.scheduleStartTime + durationMinutes * 60
        options.reminderSecondsBeforeStart = 300
        options.scheduleAttendees = attendees.map { $0.userID }
        options.isAllMicrophoneDisabled = microphoneSwitch.isOn
        options.isAllCameraDisabled = cameraSwitch.isOn
        return options
    }

    private func defaultRoomName() -> String {
        if let presetRoomName, !presetRoomName.isEmpty { return presetRoomName }
        let name = RoomKitResources.localizedFormat("roomkit.schedule_default_topic", LoginStore.shared.state.value.loginUserInfo?.displayName ?? "")
        return String(name.prefix(15))
    }

    private func localUserID() -> String { LoginStore.shared.state.value.loginUserInfo?.userID ?? "" }

    @objc private func handleBackgroundTap() { endEditing(true) }

    @objc private func back() { routerContext?.pop(animated: true) }
}

extension RoomScheduleView: UIGestureRecognizerDelegate {

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let isTouchingInput = [nameInput, passwordInput].contains { touch.view?.isDescendant(of: $0) == true }
        return !isTouchingInput
    }
}

extension RoomScheduleView: UITextFieldDelegate {

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        if textField == nameInput && textField.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
            nameInput.text = defaultRoomName()
        }
        return true
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        if textField == nameInput && textField.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
            nameInput.text = defaultRoomName()
        }
    }
}

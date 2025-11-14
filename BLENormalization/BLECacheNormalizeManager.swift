//
//  BLECacheNormalizeManager.swift
//  BLENormalization
//
//  BLE 캐싱 정상화 매니저
//  - 광고 이름과 peripheral 이름이 다른 기기를 찾아 큐에 저장
//  - 최대 3개까지 동시 연결하여 이름 동기화 수행
//  - 큐가 5초간 비면 작업 완료로 판단
//

import Foundation
import CoreBluetooth
import Combine

/// BLE 캐시 후보 구조체
struct BLECacheCandidate {
    let peripheral: CBPeripheral          // 대상 디바이스
    let advertisementName: String         // 광고에서 읽은 Local Name
}

/// BLE 캐싱 정상화 매니저
class BLECacheNormalizeManager: NSObject, ObservableObject {

    // MARK: - Properties

    private var centralManager: CBCentralManager!

    /// 캐싱 정상화 대상 디바이스 큐 (FIFO)
    private var candidateQueue: [BLECacheCandidate] = []

    /// 현재 연결 중인 디바이스들
    private var activePeripherals: [UUID: BLECacheCandidate] = [:]

    /// 최대 동시 연결 개수
    private let maxConcurrentConnections = 3

    // MARK: - 통계 카운터 (Published)

    /// 조건에 맞게 발견된 개수 (누적)
    @Published private(set) var foundCount: Int = 0

    /// 캐싱 정상화 완료된 개수
    @Published private(set) var normalizedCount: Int = 0

    /// 현재 큐에 대기 중인 개수
    @Published var queuedCount: Int = 0

    /// 현재 연결 중인 개수
    @Published var activeCount: Int = 0

    /// 작업 완료 여부
    @Published private(set) var isCompleted: Bool = false

    /// 작업 진행 중 여부
    @Published private(set) var isRunning: Bool = false

    /// 상태 텍스트
    @Published var statusText: String = "민심 돌리기 들어가는 머스크"

    // MARK: - 타이머 관련

    /// 이름 동기화 체크 타이머 (1초마다)
    private var nameCheckTimer: Timer?

    /// 빈 큐 체크 타이머 (1초마다)
    private var emptyQueueCheckTimer: Timer?

    /// 큐가 비기 시작한 시간
    private var emptyQueueSince: Date?

    // MARK: - Initialization

    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: nil)
    }

    deinit {
        stopScanningAndCleanup()
    }

    // MARK: - Public Methods

    /// 캐싱 정상화 작업 시작
    func startCacheNormalization() {
        guard centralManager.state == .poweredOn else {
            statusText = "Bluetooth가 꺼져있거나 사용 불가능합니다"
            return
        }

        // 상태 초기화
        foundCount = 0
        normalizedCount = 0
        candidateQueue.removeAll()
        activePeripherals.removeAll()
        emptyQueueSince = nil
        isCompleted = false
        isRunning = true
        queuedCount = 0
        activeCount = 0
        statusText = "스캔 중..."

        // 타이머 시작
        startNameCheckTimer()
        startEmptyQueueCheckTimer()

        // BLE 스캔 시작 (모든 디바이스 스캔)
        centralManager.scanForPeripherals(withServices: nil, options: [
            CBCentralManagerScanOptionAllowDuplicatesKey: true
        ])
    }

    /// 캐싱 정상화 작업 중지
    func stopCacheNormalization() {
        stopScanningAndCleanup()
        isRunning = false
        statusText = "중지됨"
    }

    // MARK: - Private Methods - Queue Management

    /// 조건에 맞으면 큐에 추가 (중복 방지)
    private func enqueueIfNeeded(peripheral: CBPeripheral, advertisementName: String) {
        let id = peripheral.identifier

        // 이미 큐에 있는지 확인
        let alreadyInQueue = candidateQueue.contains { $0.peripheral.identifier == id }
        if alreadyInQueue {
            return
        }

        // 이미 연결 중인지 확인
        if activePeripherals[id] != nil {
            return
        }

        let candidate = BLECacheCandidate(peripheral: peripheral, advertisementName: advertisementName)
        candidateQueue.append(candidate)
        foundCount += 1
        queuedCount = candidateQueue.count

        // 큐에 추가되면 바로 연결 시도
        tryConnectNextFromQueue()
    }

    /// 큐에서 디바이스를 꺼내 연결 시도
    private func tryConnectNextFromQueue() {
        while activePeripherals.count < maxConcurrentConnections,
              let next = candidateQueue.first {
            candidateQueue.removeFirst()
            queuedCount = candidateQueue.count

            let peripheral = next.peripheral
            activePeripherals[peripheral.identifier] = next
            activeCount = activePeripherals.count

            // 실제 BLE 연결 시도
            centralManager.connect(peripheral, options: nil)
        }
    }

    // MARK: - Private Methods - Name Sync Check

    /// 이름 동기화 체크 (peripheral.name == advertisementName)
    private func checkNameSync(for peripheral: CBPeripheral) {
        guard let candidate = activePeripherals[peripheral.identifier] else { return }

        if peripheral.name == candidate.advertisementName {
            // 캐싱 정상화 완료!
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.normalizedCount += 1
            }

            // 더 이상 유지할 필요 없으므로 연결 해제
            centralManager.cancelPeripheralConnection(peripheral)
        }
    }

    // MARK: - Private Methods - Timer Management

    /// 이름 체크 타이머 시작 (1초마다 모든 연결된 디바이스의 이름 확인)
    private func startNameCheckTimer() {
        nameCheckTimer?.invalidate()
        nameCheckTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            for candidate in self.activePeripherals.values {
                self.checkNameSync(for: candidate.peripheral)
            }
        }
    }

    /// 이름 체크 타이머 중지
    private func stopNameCheckTimer() {
        nameCheckTimer?.invalidate()
        nameCheckTimer = nil
    }

    /// 빈 큐 체크 타이머 시작 (1초마다 큐와 연결 상태 확인)
    private func startEmptyQueueCheckTimer() {
        emptyQueueCheckTimer?.invalidate()
        emptyQueueCheckTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.checkEmptyQueueTimeout()
        }
    }

    /// 빈 큐 체크 타이머 중지
    private func stopEmptyQueueCheckTimer() {
        emptyQueueCheckTimer?.invalidate()
        emptyQueueCheckTimer = nil
    }

    /// 빈 큐 타임아웃 체크 (5초간 비어있으면 완료)
    @objc private func checkEmptyQueueTimeout() {
        guard !isCompleted else { return }

        let isQueueEmpty = candidateQueue.isEmpty && activePeripherals.isEmpty

        if isQueueEmpty {
            if emptyQueueSince == nil {
                emptyQueueSince = Date()
            }

            if let since = emptyQueueSince,
               Date().timeIntervalSince(since) >= 5 {
                // 5초간 큐와 active가 모두 비어 있으면 완료
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    self.isCompleted = true
                    self.isRunning = false
                    self.statusText = "완료"
                }

                // 스캔, 타이머 등 정리
                stopScanningAndCleanup()
            }
        } else {
            // 큐나 active에 디바이스가 다시 생기면 기준 시간 초기화
            emptyQueueSince = nil
        }
    }

    /// 스캔 및 내부 상태 정리
    private func stopScanningAndCleanup() {
        // 스캔 중지
        centralManager.stopScan()

        // 타이머 정리
        stopNameCheckTimer()
        stopEmptyQueueCheckTimer()

        // 모든 연결 해제
        for (_, candidate) in activePeripherals {
            centralManager.cancelPeripheralConnection(candidate.peripheral)
        }
        activePeripherals.removeAll()
        activeCount = 0
    }
}

// MARK: - CBCentralManagerDelegate

extension BLECacheNormalizeManager: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            statusText = "Bluetooth 준비됨"
        case .poweredOff:
            statusText = "Bluetooth가 꺼져있습니다"
        case .unauthorized:
            statusText = "Bluetooth 권한이 필요합니다"
        case .unsupported:
            statusText = "이 기기는 Bluetooth를 지원하지 않습니다"
        default:
            statusText = "Bluetooth 상태 확인 중..."
        }
    }

    func centralManager(_ central: CBCentralManager,
                       didDiscover peripheral: CBPeripheral,
                       advertisementData: [String : Any],
                       rssi RSSI: NSNumber) {

        // 광고 데이터에서 Local Name 추출
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let peripheralName = peripheral.name

        // 조건: advertisement name이 nil/빈 문자열이 아니고,
        // peripheral.name과 advertisement name이 서로 다른 경우에만 큐에 추가
        if let advName = advName, !advName.isEmpty {
            if peripheralName != advName {
                enqueueIfNeeded(peripheral: peripheral, advertisementName: advName)
            }
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        // delegate 설정
        peripheral.delegate = self

        // 연결 직후에도 이름 체크 한 번 수행
        checkNameSync(for: peripheral)

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.statusText = "연결 중: \(self.activePeripherals.count)개"
        }
    }

    func centralManager(_ central: CBCentralManager,
                       didDisconnectPeripheral peripheral: CBPeripheral,
                       error: Error?) {

        // activePeripherals에서 제거
        activePeripherals.removeValue(forKey: peripheral.identifier)
        activeCount = activePeripherals.count

        // 연결이 줄었으니 큐에서 다음 후보를 연결 시도
        tryConnectNextFromQueue()

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.isRunning {
                self.statusText = "처리 중... 연결: \(self.activePeripherals.count)개"
            }
        }
    }

    func centralManager(_ central: CBCentralManager,
                       didFailToConnect peripheral: CBPeripheral,
                       error: Error?) {

        // 연결 실패 시에도 큐에서 제거하고 다음 시도
        activePeripherals.removeValue(forKey: peripheral.identifier)
        activeCount = activePeripherals.count

        tryConnectNextFromQueue()
    }
}

// MARK: - CBPeripheralDelegate

extension BLECacheNormalizeManager: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        // 필요 시 서비스 발견 처리
        // 현재는 이름 동기화만 체크하므로 별도 처리 없음
    }

    func peripheral(_ peripheral: CBPeripheral,
                   didModifyServices invalidatedServices: [CBService]) {
        // 서비스 변경 시 이름이 바뀔 수도 있으므로 체크
        checkNameSync(for: peripheral)
    }
}

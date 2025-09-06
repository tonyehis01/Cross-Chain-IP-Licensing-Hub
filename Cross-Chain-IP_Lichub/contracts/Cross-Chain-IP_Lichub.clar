;; Cross-Chain IP Licensing Hub Smart Contract
;; Manages intellectual property registration, licensing, and cross-chain operations

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_LICENSE (err u103))
(define-constant ERR_EXPIRED_LICENSE (err u104))
(define-constant ERR_INSUFFICIENT_PAYMENT (err u105))
(define-constant ERR_INVALID_CHAIN (err u106))
(define-constant BLOCKS_PER_DAY u144) ;; Approximate blocks per day
(define-constant SECONDS_PER_BLOCK u600) ;; 10 minutes per block average

;; Data Variables
(define-data-var next-ip-id uint u1)
(define-data-var next-license-id uint u1)
(define-data-var platform-fee-rate uint u250) ;; 2.5% in basis points
(define-data-var current-block-counter uint u0) ;; Manual block counter
(define-data-var contract-start-time uint u0) ;; Contract deployment timestamp

;; Initialize contract start time (called once during deployment)
(define-data-var is-initialized bool false)

;; Data Maps

;; IP Registry: stores intellectual property information
(define-map ip-registry
  uint ;; IP ID
  {
    owner: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    ip-type: (string-ascii 20), ;; "patent", "copyright", "trademark", etc.
    metadata-hash: (buff 32), ;; IPFS hash or similar
    registration-timestamp: uint,
    registration-block: uint,
    is-active: bool,
    cross-chain-enabled: bool,
    supported-chains: (list 10 (string-ascii 20))
  }
)

;; License Terms: defines licensing terms for each IP
(define-map license-terms
  uint ;; IP ID
  {
    license-type: (string-ascii 20), ;; "exclusive", "non-exclusive", "royalty-free"
    price-per-use: uint,
    royalty-rate: uint, ;; in basis points (e.g., 500 = 5%)
    max-duration-blocks: uint, ;; in blocks
    transferable: bool,
    commercial-use: bool,
    attribution-required: bool
  }
)

;; Active Licenses: tracks issued licenses
(define-map active-licenses
  uint ;; License ID
  {
    ip-id: uint,
    licensee: principal,
    license-type: (string-ascii 20),
    start-block: uint,
    end-block: uint,
    start-timestamp: uint,
    end-timestamp: uint,
    payment-amount: uint,
    target-chain: (string-ascii 20),
    is-active: bool,
    usage-count: uint,
    max-usage: uint
  }
)

;; Cross-Chain Bridges: manages supported blockchain bridges
(define-map cross-chain-bridges
  (string-ascii 20) ;; Chain ID
  {
    bridge-contract: (string-ascii 100),
    is-active: bool,
    fee-rate: uint,
    supported-operations: (list 5 (string-ascii 20))
  }
)

;; Royalty Tracking: tracks royalty payments
(define-map royalty-payments
  {ip-id: uint, period: uint} ;; Composite key
  {
    total-earned: uint,
    payments-count: uint,
    last-payment-block: uint,
    last-payment-timestamp: uint
  }
)

;; IP Owner Registry: maps owners to their IPs
(define-map owner-ips
  principal
  (list 50 uint) ;; List of IP IDs owned
)

;; Block timestamp tracking for time-based operations
(define-map block-timestamps
  uint ;; block number
  uint ;; timestamp
)

;; Private Functions

;; Initialize contract (should be called once after deployment)
(define-private (initialize-contract)
  (if (not (var-get is-initialized))
    (begin
      (var-set contract-start-time u1640995200) ;; Set to a reasonable start time (Jan 1, 2022)
      (var-set is-initialized true)
      (map-set block-timestamps u0 u1640995200)
      true)
    true)
)

;; Get current block number (manual counter)
(define-private (get-current-block)
  (var-get current-block-counter)
)

;; Get current timestamp estimate based on block progression
(define-private (get-estimated-timestamp)
  (let ((current-block (var-get current-block-counter))
        (start-time (var-get contract-start-time)))
    (+ start-time (* current-block SECONDS_PER_BLOCK))
  )
)

;; Increment block counter (called with each major operation)
(define-private (increment-block-counter)
  (let ((new-block (+ (var-get current-block-counter) u1)))
    (var-set current-block-counter new-block)
    (map-set block-timestamps new-block (get-estimated-timestamp))
    new-block
  )
)

;; Update royalty tracking
(define-private (update-royalty-tracking (ip-id uint) (amount uint))
  (let (
    (current-block (get-current-block))
    (current-period (/ current-block u1008)) ;; Roughly weekly periods (7 days * 144 blocks)
    (current-timestamp (get-estimated-timestamp))
    (current-royalty (default-to 
      {total-earned: u0, payments-count: u0, last-payment-block: u0, last-payment-timestamp: u0}
      (map-get? royalty-payments {ip-id: ip-id, period: current-period})))
  )
    (map-set royalty-payments {ip-id: ip-id, period: current-period} {
      total-earned: (+ (get total-earned current-royalty) amount),
      payments-count: (+ (get payments-count current-royalty) u1),
      last-payment-block: current-block,
      last-payment-timestamp: current-timestamp
    })
  )
)

;; Check if license is expired based on block count
(define-private (is-license-expired (license-data {ip-id: uint, licensee: principal, license-type: (string-ascii 20), start-block: uint, end-block: uint, start-timestamp: uint, end-timestamp: uint, payment-amount: uint, target-chain: (string-ascii 20), is-active: bool, usage-count: uint, max-usage: uint}))
  (> (get-current-block) (get end-block license-data))
)

;; Helper function to check if a chain-id is in the supported chains list
(define-private (is-chain-supported (supported-chains (list 10 (string-ascii 20))) (target-chain (string-ascii 20)))
  (is-some (index-of supported-chains target-chain))
)

;; Public Functions

;; Initialize the contract (must be called first)
(define-public (initialize)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (initialize-contract)
    (ok true)
  )
)

;; Advance block counter manually (for testing and progression)
(define-public (advance-block)
  (begin
    (increment-block-counter)
    (ok (get-current-block))
  )
)

;; Register new intellectual property
(define-public (register-ip 
  (title (string-ascii 100))
  (description (string-ascii 500))
  (ip-type (string-ascii 20))
  (metadata-hash (buff 32))
  (cross-chain-enabled bool)
  (supported-chains (list 10 (string-ascii 20))))
  
  (let ((ip-id (var-get next-ip-id))
        (current-block (increment-block-counter))
        (current-timestamp (get-estimated-timestamp)))
    (begin
      ;; Ensure contract is initialized
      (initialize-contract)
      
      ;; Store IP information
      (map-set ip-registry ip-id {
        owner: tx-sender,
        title: title,
        description: description,
        ip-type: ip-type,
        metadata-hash: metadata-hash,
        registration-timestamp: current-timestamp,
        registration-block: current-block,
        is-active: true,
        cross-chain-enabled: cross-chain-enabled,
        supported-chains: supported-chains
      })
      
      ;; Update owner's IP list
      (map-set owner-ips tx-sender 
        (unwrap-panic (as-max-len? 
          (append (default-to (list) (map-get? owner-ips tx-sender)) ip-id) 
          u50)))
      
      ;; Increment IP counter
      (var-set next-ip-id (+ ip-id u1))
      
      ;; Emit event
      (print {event: "ip-registered", ip-id: ip-id, owner: tx-sender, block: current-block})
      (ok ip-id)
    )
  )
)

;; Set licensing terms for an IP
(define-public (set-license-terms
  (ip-id uint)
  (license-type (string-ascii 20))
  (price-per-use uint)
  (royalty-rate uint)
  (max-duration-days uint) ;; Duration in days
  (transferable bool)
  (commercial-use bool)
  (attribution-required bool))
  
  (let ((ip-data (unwrap! (map-get? ip-registry ip-id) ERR_NOT_FOUND))
        (max-duration-blocks (* max-duration-days BLOCKS_PER_DAY)))
    (begin
      ;; Check ownership
      (asserts! (is-eq (get owner ip-data) tx-sender) ERR_UNAUTHORIZED)
      
      ;; Set license terms
      (map-set license-terms ip-id {
        license-type: license-type,
        price-per-use: price-per-use,
        royalty-rate: royalty-rate,
        max-duration-blocks: max-duration-blocks,
        transferable: transferable,
        commercial-use: commercial-use,
        attribution-required: attribution-required
      })
      
      (print {event: "license-terms-set", ip-id: ip-id})
      (ok true)
    )
  )
)

;; Purchase a license for an IP
(define-public (purchase-license
  (ip-id uint)
  (duration-days uint) ;; Duration in days
  (max-usage uint)
  (target-chain-id (string-ascii 20)))
  
  (let (
    (ip-data (unwrap! (map-get? ip-registry ip-id) ERR_NOT_FOUND))
    (terms (unwrap! (map-get? license-terms ip-id) ERR_NOT_FOUND))
    (license-id (var-get next-license-id))
    (current-block (increment-block-counter))
    (current-timestamp (get-estimated-timestamp))
    (duration-blocks (* duration-days BLOCKS_PER_DAY))
    (end-block (+ current-block duration-blocks))
    (end-timestamp (+ current-timestamp (* duration-days u86400))) ;; 86400 seconds per day
    (payment-amount (* (get price-per-use terms) max-usage))
    (platform-fee (/ (* payment-amount (var-get platform-fee-rate)) u10000))
    (owner-payment (- payment-amount platform-fee))
  )
    (begin
      ;; Verify IP is active
      (asserts! (get is-active ip-data) ERR_INVALID_LICENSE)
      
      ;; Check if chain is supported (if cross-chain enabled)
      (if (get cross-chain-enabled ip-data)
        (asserts! (is-chain-supported (get supported-chains ip-data) target-chain-id) ERR_INVALID_CHAIN)
        true)
      
      ;; Verify duration doesn't exceed maximum
      (asserts! (<= duration-blocks (get max-duration-blocks terms)) ERR_INVALID_LICENSE)
      
      ;; Process payment (simplified - in real implementation would use STX transfer)
      (asserts! (>= payment-amount u0) ERR_INSUFFICIENT_PAYMENT) ;; Basic validation
      
      ;; Create license
      (map-set active-licenses license-id {
        ip-id: ip-id,
        licensee: tx-sender,
        license-type: (get license-type terms),
        start-block: current-block,
        end-block: end-block,
        start-timestamp: current-timestamp,
        end-timestamp: end-timestamp,
        payment-amount: payment-amount,
        target-chain: target-chain-id,
        is-active: true,
        usage-count: u0,
        max-usage: max-usage
      })
      
      ;; Update royalty tracking
      (update-royalty-tracking ip-id owner-payment)
      
      ;; Increment license counter
      (var-set next-license-id (+ license-id u1))
      
      ;; Emit event
      (print {
        event: "license-purchased", 
        license-id: license-id, 
        ip-id: ip-id, 
        licensee: tx-sender,
        target-chain: target-chain-id,
        duration-days: duration-days,
        end-block: end-block
      })
      
      (ok license-id)
    )
  )
)

;; Use a license (increment usage counter)
(define-public (use-license (license-id uint))
  (let ((license (unwrap! (map-get? active-licenses license-id) ERR_NOT_FOUND))
        (current-block (increment-block-counter)))
    (begin
      ;; Check if license is active and not expired
      (asserts! (get is-active license) ERR_INVALID_LICENSE)
      (asserts! (<= current-block (get end-block license)) ERR_EXPIRED_LICENSE)
      (asserts! (< (get usage-count license) (get max-usage license)) ERR_INVALID_LICENSE)
      
      ;; Check if caller is licensee
      (asserts! (is-eq (get licensee license) tx-sender) ERR_UNAUTHORIZED)
      
      ;; Increment usage count
      (map-set active-licenses license-id 
        (merge license {usage-count: (+ (get usage-count license) u1)}))
      
      (print {
        event: "license-used", 
        license-id: license-id, 
        usage-count: (+ (get usage-count license) u1),
        current-block: current-block
      })
      (ok true)
    )
  )
)

;; Transfer license ownership (if transferable)
(define-public (transfer-license (license-id uint) (new-licensee principal))
  (let ((license (unwrap! (map-get? active-licenses license-id) ERR_NOT_FOUND))
        (current-block (increment-block-counter)))
    (begin
      ;; Check if caller is current licensee
      (asserts! (is-eq (get licensee license) tx-sender) ERR_UNAUTHORIZED)
      
      ;; Check if license is not expired
      (asserts! (<= current-block (get end-block license)) ERR_EXPIRED_LICENSE)
      
      ;; Check if license is transferable
      (let ((ip-data (unwrap! (map-get? ip-registry (get ip-id license)) ERR_NOT_FOUND))
            (terms (unwrap! (map-get? license-terms (get ip-id license)) ERR_NOT_FOUND)))
        (begin
          (asserts! (get transferable terms) ERR_INVALID_LICENSE)
          
          ;; Transfer license
          (map-set active-licenses license-id 
            (merge license {licensee: new-licensee}))
          
          (print {event: "license-transferred", license-id: license-id, new-licensee: new-licensee})
          (ok true)
        )
      )
    )
  )
)

;; Register cross-chain bridge
(define-public (register-bridge
  (target-chain-id (string-ascii 20))
  (bridge-contract (string-ascii 100))
  (fee-rate uint)
  (supported-operations (list 5 (string-ascii 20))))
  
  (begin
    ;; Only contract owner can register bridges
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set cross-chain-bridges target-chain-id {
      bridge-contract: bridge-contract,
      is-active: true,
      fee-rate: fee-rate,
      supported-operations: supported-operations
    })
    
    (print {event: "bridge-registered", target-chain: target-chain-id})
    (ok true)
  )
)

;; Read-only Functions

;; Get current block and timestamp info
(define-read-only (get-current-info)
  {
    current-block: (var-get current-block-counter),
    estimated-timestamp: (get-estimated-timestamp),
    contract-start-time: (var-get contract-start-time),
    is-initialized: (var-get is-initialized)
  }
)

;; Get IP information
(define-read-only (get-ip-info (ip-id uint))
  (map-get? ip-registry ip-id)
)

;; Get license terms
(define-read-only (get-license-terms (ip-id uint))
  (map-get? license-terms ip-id)
)

;; Get active license
(define-read-only (get-license-info (license-id uint))
  (map-get? active-licenses license-id)
)

;; Check if license is valid and active
(define-read-only (is-license-valid (license-id uint))
  (match (map-get? active-licenses license-id)
    license (and 
      (get is-active license)
      (<= (var-get current-block-counter) (get end-block license))
      (< (get usage-count license) (get max-usage license)))
    false
  )
)

;; Get owner's IPs
(define-read-only (get-owner-ips (owner principal))
  (default-to (list) (map-get? owner-ips owner))
)

;; Get royalty information
(define-read-only (get-royalty-info (ip-id uint) (period uint))
  (map-get? royalty-payments {ip-id: ip-id, period: period})
)

;; Get bridge information
(define-read-only (get-bridge-info (target-chain-id (string-ascii 20)))
  (map-get? cross-chain-bridges target-chain-id)
)

;; Get platform fee rate
(define-read-only (get-platform-fee-rate)
  (var-get platform-fee-rate)
)

;; Get timestamp for a specific block
(define-read-only (get-block-timestamp (block-num uint))
  (map-get? block-timestamps block-num)
)

;; Administrative Functions

;; Update platform fee rate (only owner)
(define-public (set-platform-fee-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= new-rate u1000) (err u107)) ;; Max 10%
    (var-set platform-fee-rate new-rate)
    (ok true)
  )
)

;; Deactivate IP (only owner)
(define-public (deactivate-ip (ip-id uint))
  (let ((ip-data (unwrap! (map-get? ip-registry ip-id) ERR_NOT_FOUND)))
    (begin
      (asserts! (is-eq (get owner ip-data) tx-sender) ERR_UNAUTHORIZED)
      (map-set ip-registry ip-id (merge ip-data {is-active: false}))
      (print {event: "ip-deactivated", ip-id: ip-id})
      (ok true)
    )
  )
)

;; Emergency pause bridge (only contract owner)
(define-public (pause-bridge (target-chain-id (string-ascii 20)))
  (let ((bridge (unwrap! (map-get? cross-chain-bridges target-chain-id) ERR_NOT_FOUND)))
    (begin
      (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
      (map-set cross-chain-bridges target-chain-id (merge bridge {is-active: false}))
      (print {event: "bridge-paused", target-chain: target-chain-id})
      (ok true)
    )
  )
)

;; Bulk advance blocks (for testing)
(define-public (advance-blocks (count uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= count u100) (err u108)) ;; Prevent excessive advancement
    (fold advance-single-block (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16 u17 u18 u19 u20 u21 u22 u23 u24 u25 u26 u27 u28 u29 u30 u31 u32 u33 u34 u35 u36 u37 u38 u39 u40 u41 u42 u43 u44 u45 u46 u47 u48 u49 u50 u51 u52 u53 u54 u55 u56 u57 u58 u59 u60 u61 u62 u63 u64 u65 u66 u67 u68 u69 u70 u71 u72 u73 u74 u75 u76 u77 u78 u79 u80 u81 u82 u83 u84 u85 u86 u87 u88 u89 u90 u91 u92 u93 u94 u95 u96 u97 u98 u99 u100) count)
    (ok (get-current-block))
  )
)

;; Helper function for bulk advancement
(define-private (advance-single-block (item uint) (remaining uint))
  (if (> remaining u0)
    (begin
      (increment-block-counter)
      (- remaining u1))
    remaining)
)
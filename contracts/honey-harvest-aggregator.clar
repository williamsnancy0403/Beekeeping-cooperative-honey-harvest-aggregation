;; Honey Harvest Aggregator Smart Contract
;; Collect member harvests, coordinate bottling operations, manage quality testing,
;; distribute revenues, and market cooperative honey

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-NOT-MEMBER (err u101))
(define-constant ERR-HARVEST-NOT-FOUND (err u102))
(define-constant ERR-BATCH-NOT-FOUND (err u103))
(define-constant ERR-INVALID-AMOUNT (err u104))
(define-constant ERR-ALREADY-MEMBER (err u105))
(define-constant ERR-INSUFFICIENT-BALANCE (err u106))
(define-constant ERR-BATCH-ALREADY-BOTTLED (err u107))
(define-constant ERR-QUALITY-TEST-FAILED (err u108))

;; Data Variables
(define-data-var member-counter uint u0)
(define-data-var harvest-counter uint u0)
(define-data-var batch-counter uint u0)
(define-data-var sale-counter uint u0)
(define-data-var total-honey-collected uint u0)
(define-data-var total-revenue uint u0)

;; Data Maps

;; Cooperative members
(define-map members
  { member-id: uint }
  {
    member-address: principal,
    name: (string-utf8 100),
    apiary-location: (string-utf8 200),
    hive-count: uint,
    joined-at: uint,
    total-contributed: uint,
    total-earnings: uint,
    active: bool
  }
)

;; Member address lookup
(define-map member-lookup
  { member-address: principal }
  { member-id: uint }
)

;; Individual honey harvests
(define-map harvests
  { harvest-id: uint }
  {
    member-id: uint,
    amount-kg: uint,
    harvest-date: uint,
    quality-score: uint,
    moisture-content: uint,
    batch-id: (optional uint),
    submitted-at: uint
  }
)

;; Bottling batches
(define-map batches
  { batch-id: uint }
  {
    total-amount-kg: uint,
    harvest-ids: (list 50 uint),
    bottling-date: uint,
    bottles-produced: uint,
    quality-approved: bool,
    batch-label: (string-utf8 100),
    created-by: principal
  }
)

;; Quality test results
(define-map quality-tests
  { test-id: uint }
  {
    batch-id: uint,
    test-date: uint,
    tester: principal,
    moisture-level: uint,
    purity-score: uint,
    color-grade: (string-ascii 20),
    passed: bool,
    notes: (string-utf8 300)
  }
)

;; Sales records
(define-map sales
  { sale-id: uint }
  {
    batch-id: uint,
    bottles-sold: uint,
    price-per-bottle: uint,
    total-revenue: uint,
    sale-date: uint,
    buyer-info: (string-utf8 200)
  }
)

;; Member harvest tracking
(define-map member-harvests
  { member-id: uint }
  { harvest-ids: (list 100 uint) }
)

;; Revenue distribution tracking
(define-map revenue-distributions
  { member-id: uint, sale-id: uint }
  { share-amount: uint, distributed-at: uint }
)

;; Private Functions

;; Check if caller is contract owner
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

;; Check if address is a member
(define-private (is-member (address principal))
  (is-some (map-get? member-lookup { member-address: address }))
)

;; Get member ID from address
(define-private (get-member-id (address principal))
  (ok (get member-id (unwrap! (map-get? member-lookup { member-address: address }) ERR-NOT-MEMBER)))
)

;; Validate quality parameters
(define-private (validate-quality (quality-score uint) (moisture-content uint))
  (and
    (>= quality-score u1)
    (<= quality-score u100)
    (<= moisture-content u20)
  )
)

;; Public Functions

;; Register a new cooperative member
(define-public (register-member
    (name (string-utf8 100))
    (apiary-location (string-utf8 200))
    (hive-count uint))
  (let
    (
      (new-member-id (+ (var-get member-counter) u1))
      (current-time block-height)
    )
    (asserts! (not (is-member tx-sender)) ERR-ALREADY-MEMBER)
    (asserts! (> hive-count u0) ERR-INVALID-AMOUNT)
    
    ;; Create member record
    (map-set members
      { member-id: new-member-id }
      {
        member-address: tx-sender,
        name: name,
        apiary-location: apiary-location,
        hive-count: hive-count,
        joined-at: current-time,
        total-contributed: u0,
        total-earnings: u0,
        active: true
      }
    )
    
    ;; Create address lookup
    (map-set member-lookup
      { member-address: tx-sender }
      { member-id: new-member-id }
    )
    
    ;; Update counter
    (var-set member-counter new-member-id)
    
    (ok new-member-id)
  )
)

;; Submit a harvest
(define-public (submit-harvest
    (amount-kg uint)
    (quality-score uint)
    (moisture-content uint))
  (let
    (
      (member-id (try! (get-member-id tx-sender)))
      (new-harvest-id (+ (var-get harvest-counter) u1))
      (current-time block-height)
    )
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (> amount-kg u0) ERR-INVALID-AMOUNT)
    (asserts! (validate-quality quality-score moisture-content) ERR-QUALITY-TEST-FAILED)
    
    ;; Create harvest record
    (map-set harvests
      { harvest-id: new-harvest-id }
      {
        member-id: member-id,
        amount-kg: amount-kg,
        harvest-date: current-time,
        quality-score: quality-score,
        moisture-content: moisture-content,
        batch-id: none,
        submitted-at: current-time
      }
    )
    
    ;; Update member's harvest list
    (match (map-get? member-harvests { member-id: member-id })
      existing-harvests
        (map-set member-harvests
          { member-id: member-id }
          { harvest-ids: (unwrap-panic (as-max-len? (append (get harvest-ids existing-harvests) new-harvest-id) u100)) }
        )
      (map-set member-harvests
        { member-id: member-id }
        { harvest-ids: (list new-harvest-id) }
      )
    )
    
    ;; Update member's total contribution
    (let
      (
        (member-data (unwrap-panic (map-get? members { member-id: member-id })))
      )
      (map-set members
        { member-id: member-id }
        (merge member-data { total-contributed: (+ (get total-contributed member-data) amount-kg) })
      )
    )
    
    ;; Update totals
    (var-set harvest-counter new-harvest-id)
    (var-set total-honey-collected (+ (var-get total-honey-collected) amount-kg))
    
    (ok new-harvest-id)
  )
)

;; Create a bottling batch
(define-public (create-batch
    (harvest-ids (list 50 uint))
    (batch-label (string-utf8 100)))
  (let
    (
      (new-batch-id (+ (var-get batch-counter) u1))
      (current-time block-height)
      (total-amount (fold calculate-batch-total harvest-ids u0))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> (len harvest-ids) u0) ERR-INVALID-AMOUNT)
    
    ;; Create batch record
    (map-set batches
      { batch-id: new-batch-id }
      {
        total-amount-kg: total-amount,
        harvest-ids: harvest-ids,
        bottling-date: current-time,
        bottles-produced: u0,
        quality-approved: false,
        batch-label: batch-label,
        created-by: tx-sender
      }
    )
    
    ;; Update harvest records with batch ID
    (map update-harvest-batch-id harvest-ids)
    
    ;; Update counter
    (var-set batch-counter new-batch-id)
    
    (ok new-batch-id)
  )
)

;; Helper function to calculate batch total
(define-private (calculate-batch-total (harvest-id uint) (accumulated uint))
  (match (map-get? harvests { harvest-id: harvest-id })
    harvest-data (+ accumulated (get amount-kg harvest-data))
    accumulated
  )
)

;; Helper function to update harvest with batch ID
(define-private (update-harvest-batch-id (harvest-id uint))
  (match (map-get? harvests { harvest-id: harvest-id })
    harvest-data
      (map-set harvests
        { harvest-id: harvest-id }
        (merge harvest-data { batch-id: (some (var-get batch-counter)) })
      )
    false
  )
)

;; Complete bottling operation
(define-public (complete-bottling (batch-id uint) (bottles-produced uint))
  (let
    (
      (batch-data (unwrap! (map-get? batches { batch-id: batch-id }) ERR-BATCH-NOT-FOUND))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> bottles-produced u0) ERR-INVALID-AMOUNT)
    
    ;; Update batch with bottle count
    (map-set batches
      { batch-id: batch-id }
      (merge batch-data { bottles-produced: bottles-produced })
    )
    
    (ok true)
  )
)

;; Approve quality test
(define-public (approve-quality
    (batch-id uint)
    (moisture-level uint)
    (purity-score uint)
    (color-grade (string-ascii 20))
    (notes (string-utf8 300)))
  (let
    (
      (batch-data (unwrap! (map-get? batches { batch-id: batch-id }) ERR-BATCH-NOT-FOUND))
      (test-id (+ batch-id u1000))
      (current-time block-height)
      (passed (and (<= moisture-level u18) (>= purity-score u80)))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    
    ;; Record quality test
    (map-set quality-tests
      { test-id: test-id }
      {
        batch-id: batch-id,
        test-date: current-time,
        tester: tx-sender,
        moisture-level: moisture-level,
        purity-score: purity-score,
        color-grade: color-grade,
        passed: passed,
        notes: notes
      }
    )
    
    ;; Update batch quality status
    (map-set batches
      { batch-id: batch-id }
      (merge batch-data { quality-approved: passed })
    )
    
    (ok passed)
  )
)

;; Record a sale
(define-public (record-sale
    (batch-id uint)
    (bottles-sold uint)
    (price-per-bottle uint)
    (buyer-info (string-utf8 200)))
  (let
    (
      (new-sale-id (+ (var-get sale-counter) u1))
      (sale-revenue (* bottles-sold price-per-bottle))
      (current-time block-height)
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> bottles-sold u0) ERR-INVALID-AMOUNT)
    (asserts! (is-some (map-get? batches { batch-id: batch-id })) ERR-BATCH-NOT-FOUND)
    
    ;; Create sale record
    (map-set sales
      { sale-id: new-sale-id }
      {
        batch-id: batch-id,
        bottles-sold: bottles-sold,
        price-per-bottle: price-per-bottle,
        total-revenue: sale-revenue,
        sale-date: current-time,
        buyer-info: buyer-info
      }
    )
    
    ;; Update counters
    (var-set sale-counter new-sale-id)
    (var-set total-revenue (+ (var-get total-revenue) sale-revenue))
    
    (ok new-sale-id)
  )
)

;; Distribute revenue to member
(define-public (distribute-revenue (member-id uint) (sale-id uint) (share-amount uint))
  (let
    (
      (member-data (unwrap! (map-get? members { member-id: member-id }) ERR-NOT-MEMBER))
      (current-time block-height)
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> share-amount u0) ERR-INVALID-AMOUNT)
    
    ;; Record distribution
    (map-set revenue-distributions
      { member-id: member-id, sale-id: sale-id }
      { share-amount: share-amount, distributed-at: current-time }
    )
    
    ;; Update member earnings
    (map-set members
      { member-id: member-id }
      (merge member-data { total-earnings: (+ (get total-earnings member-data) share-amount) })
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get member details
(define-read-only (get-member (member-id uint))
  (map-get? members { member-id: member-id })
)

;; Get member by address
(define-read-only (get-member-by-address (address principal))
  (match (map-get? member-lookup { member-address: address })
    lookup (map-get? members { member-id: (get member-id lookup) })
    none
  )
)

;; Get harvest details
(define-read-only (get-harvest (harvest-id uint))
  (map-get? harvests { harvest-id: harvest-id })
)

;; Get batch details
(define-read-only (get-batch (batch-id uint))
  (map-get? batches { batch-id: batch-id })
)

;; Get sale details
(define-read-only (get-sale (sale-id uint))
  (map-get? sales { sale-id: sale-id })
)

;; Get quality test
(define-read-only (get-quality-test (test-id uint))
  (map-get? quality-tests { test-id: test-id })
)

;; Get member harvests
(define-read-only (get-member-harvests (member-id uint))
  (map-get? member-harvests { member-id: member-id })
)

;; Get revenue distribution
(define-read-only (get-revenue-distribution (member-id uint) (sale-id uint))
  (map-get? revenue-distributions { member-id: member-id, sale-id: sale-id })
)

;; Get statistics
(define-read-only (get-total-honey-collected)
  (ok (var-get total-honey-collected))
)

(define-read-only (get-total-revenue)
  (ok (var-get total-revenue))
)

(define-read-only (get-member-count)
  (ok (var-get member-counter))
)

(define-read-only (get-harvest-count)
  (ok (var-get harvest-counter))
)

(define-read-only (get-batch-count)
  (ok (var-get batch-counter))
)


;; title: honey-harvest-aggregator
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;


;; Skill Certification Platform - E-Learning Micro-Certification Tokens
;; This contract manages the issuance and verification of skill badges as NFTs
;; Educational institutions can mint badges for learners upon course completion

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-badge-not-found (err u102))
(define-constant err-not-badge-owner (err u103))
(define-constant err-badge-revoked (err u104))
(define-constant err-issuer-not-approved (err u105))
(define-constant err-skill-not-found (err u106))
(define-constant err-invalid-recipient (err u107))
(define-constant err-already-revoked (err u108))
(define-constant err-issuer-already-exists (err u109))
(define-constant err-skill-already-exists (err u110))
(define-constant err-invalid-metadata (err u111))
(define-constant err-transfer-failed (err u112))

;; Data Variables
(define-data-var badge-id-nonce uint u0)
(define-data-var skill-id-nonce uint u0)
(define-data-var issuer-id-nonce uint u0)
(define-data-var platform-fee uint u0)
(define-data-var total-badges-minted uint u0)
(define-data-var total-badges-revoked uint u0)

;; Data Maps

;; Badge ownership and metadata
(define-map badges
  { badge-id: uint }
  {
    owner: principal,
    skill-id: uint,
    issuer-id: uint,
    issued-at: uint,
    metadata-uri: (string-ascii 256),
    revoked: bool,
    score: uint,
    expiry-block: (optional uint)
  }
)

;; Skill category definitions
(define-map skills
  { skill-id: uint }
  {
    name: (string-ascii 64),
    category: (string-ascii 64),
    description: (string-ascii 256),
    created-at: uint,
    active: bool,
    min-score: uint,
    max-score: uint
  }
)

;; Approved issuer registry
(define-map issuers
  { issuer-id: uint }
  {
    principal: principal,
    name: (string-ascii 128),
    approved: bool,
    total-issued: uint,
    registered-at: uint,
    accreditation-uri: (string-ascii 256)
  }
)

;; Principal to issuer-id mapping
(define-map principal-to-issuer
  { issuer-principal: principal }
  { issuer-id: uint }
)

;; Owner badge inventory
(define-map owner-badge-count
  { owner: principal }
  { count: uint }
)

;; Skill-specific badge count
(define-map skill-badge-count
  { skill-id: uint }
  { count: uint }
)

;; Badge transfer history
(define-map badge-transfer-log
  { badge-id: uint, transfer-index: uint }
  {
    from: principal,
    to: principal,
    transferred-at: uint
  }
)

(define-map badge-transfer-count
  { badge-id: uint }
  { count: uint }
)

;; Read-only functions

(define-read-only (get-badge-details (badge-id uint))
  (map-get? badges { badge-id: badge-id })
)

(define-read-only (get-skill-details (skill-id uint))
  (map-get? skills { skill-id: skill-id })
)

(define-read-only (get-issuer-details (issuer-id uint))
  (map-get? issuers { issuer-id: issuer-id })
)

(define-read-only (get-issuer-by-principal (issuer-principal principal))
  (match (map-get? principal-to-issuer { issuer-principal: issuer-principal })
    issuer-data (map-get? issuers { issuer-id: (get issuer-id issuer-data) })
    none
  )
)

(define-read-only (get-badge-owner (badge-id uint))
  (match (map-get? badges { badge-id: badge-id })
    badge (ok (get owner badge))
    err-badge-not-found
  )
)

(define-read-only (is-badge-valid (badge-id uint))
  (match (map-get? badges { badge-id: badge-id })
    badge (ok (and 
      (not (get revoked badge))
      (match (get expiry-block badge)
        expiry (< stacks-block-height expiry)
        true
      )
    ))
    err-badge-not-found
  )
)

(define-read-only (get-owner-badge-count (owner principal))
  (default-to { count: u0 } (map-get? owner-badge-count { owner: owner }))
)

(define-read-only (get-skill-badge-count (skill-id uint))
  (default-to { count: u0 } (map-get? skill-badge-count { skill-id: skill-id }))
)

(define-read-only (get-total-badges-minted)
  (ok (var-get total-badges-minted))
)

(define-read-only (get-total-badges-revoked)
  (ok (var-get total-badges-revoked))
)

(define-read-only (get-badge-transfer-history (badge-id uint) (transfer-index uint))
  (map-get? badge-transfer-log { badge-id: badge-id, transfer-index: transfer-index })
)

(define-read-only (get-badge-transfer-count (badge-id uint))
  (default-to { count: u0 } (map-get? badge-transfer-count { badge-id: badge-id }))
)

(define-read-only (get-platform-fee)
  (ok (var-get platform-fee))
)

;; Private functions

(define-private (increment-owner-badge-count (owner principal))
  (let
    (
      (current-count (get count (get-owner-badge-count owner)))
    )
    (map-set owner-badge-count
      { owner: owner }
      { count: (+ current-count u1) }
    )
  )
)

(define-private (decrement-owner-badge-count (owner principal))
  (let
    (
      (current-count (get count (get-owner-badge-count owner)))
    )
    (if (> current-count u0)
      (map-set owner-badge-count
        { owner: owner }
        { count: (- current-count u1) }
      )
      false
    )
  )
)

(define-private (increment-skill-badge-count (skill-id uint))
  (let
    (
      (current-count (get count (get-skill-badge-count skill-id)))
    )
    (map-set skill-badge-count
      { skill-id: skill-id }
      { count: (+ current-count u1) }
    )
  )
)

(define-private (record-transfer (badge-id uint) (from principal) (to principal))
  (let
    (
      (transfer-count (get count (get-badge-transfer-count badge-id)))
    )
    (begin
      (map-set badge-transfer-log
        { badge-id: badge-id, transfer-index: transfer-count }
        { from: from, to: to, transferred-at: stacks-block-height }
      )
      (map-set badge-transfer-count
        { badge-id: badge-id }
        { count: (+ transfer-count u1) }
      )
    )
  )
)

;; Public functions - Admin

(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set platform-fee new-fee)
    (ok true)
  )
)

(define-public (register-issuer (issuer-principal principal) (issuer-name (string-ascii 128)) (accreditation-uri (string-ascii 256)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? principal-to-issuer { issuer-principal: issuer-principal })) err-issuer-already-exists)
    (let
      (
        (new-issuer-id (+ (var-get issuer-id-nonce) u1))
      )
      (map-set issuers
        { issuer-id: new-issuer-id }
        {
          principal: issuer-principal,
          name: issuer-name,
          approved: true,
          total-issued: u0,
          registered-at: stacks-block-height,
          accreditation-uri: accreditation-uri
        }
      )
      (map-set principal-to-issuer
        { issuer-principal: issuer-principal }
        { issuer-id: new-issuer-id }
      )
      (var-set issuer-id-nonce new-issuer-id)
      (ok new-issuer-id)
    )
  )
)

(define-public (update-issuer-approval (issuer-id uint) (approved bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? issuers { issuer-id: issuer-id })
      issuer-data
        (begin
          (map-set issuers
            { issuer-id: issuer-id }
            (merge issuer-data { approved: approved })
          )
          (ok true)
        )
      err-issuer-not-approved
    )
  )
)

(define-public (create-skill (skill-name (string-ascii 64)) (category (string-ascii 64)) (description (string-ascii 256)) (min-score uint) (max-score uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> (len skill-name) u0) err-invalid-metadata)
    (let
      (
        (new-skill-id (+ (var-get skill-id-nonce) u1))
      )
      (map-set skills
        { skill-id: new-skill-id }
        {
          name: skill-name,
          category: category,
          description: description,
          created-at: stacks-block-height,
          active: true,
          min-score: min-score,
          max-score: max-score
        }
      )
      (var-set skill-id-nonce new-skill-id)
      (ok new-skill-id)
    )
  )
)

(define-public (update-skill-status (skill-id uint) (active bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? skills { skill-id: skill-id })
      skill-data
        (begin
          (map-set skills
            { skill-id: skill-id }
            (merge skill-data { active: active })
          )
          (ok true)
        )
      err-skill-not-found
    )
  )
)

;; Public functions - Issuer

(define-public (mint-badge (recipient principal) (skill-id uint) (metadata-uri (string-ascii 256)) (score uint) (expiry-block (optional uint)))
  (let
    (
      (issuer-mapping (unwrap! (map-get? principal-to-issuer { issuer-principal: tx-sender }) err-issuer-not-approved))
      (issuer-id (get issuer-id issuer-mapping))
      (issuer-data (unwrap! (map-get? issuers { issuer-id: issuer-id }) err-issuer-not-approved))
      (skill-data (unwrap! (map-get? skills { skill-id: skill-id }) err-skill-not-found))
      (new-badge-id (+ (var-get badge-id-nonce) u1))
    )
    (asserts! (get approved issuer-data) err-not-authorized)
    (asserts! (get active skill-data) err-skill-not-found)
    (asserts! (not (is-eq recipient contract-owner)) err-invalid-recipient)
    (asserts! (>= score (get min-score skill-data)) err-invalid-metadata)
    (asserts! (<= score (get max-score skill-data)) err-invalid-metadata)
    (map-set badges
      { badge-id: new-badge-id }
      {
        owner: recipient,
        skill-id: skill-id,
        issuer-id: issuer-id,
        issued-at: stacks-block-height,
        metadata-uri: metadata-uri,
        revoked: false,
        score: score,
        expiry-block: expiry-block
      }
    )
    (map-set issuers
      { issuer-id: issuer-id }
      (merge issuer-data { total-issued: (+ (get total-issued issuer-data) u1) })
    )
    (increment-owner-badge-count recipient)
    (increment-skill-badge-count skill-id)
    (var-set badge-id-nonce new-badge-id)
    (var-set total-badges-minted (+ (var-get total-badges-minted) u1))
    (ok new-badge-id)
  )
)

(define-public (revoke-badge (badge-id uint))
  (let
    (
      (badge-data (unwrap! (map-get? badges { badge-id: badge-id }) err-badge-not-found))
      (issuer-mapping (unwrap! (map-get? principal-to-issuer { issuer-principal: tx-sender }) err-not-authorized))
      (issuer-id (get issuer-id issuer-mapping))
    )
    (asserts! (is-eq issuer-id (get issuer-id badge-data)) err-not-authorized)
    (asserts! (not (get revoked badge-data)) err-already-revoked)
    (map-set badges
      { badge-id: badge-id }
      (merge badge-data { revoked: true })
    )
    (var-set total-badges-revoked (+ (var-get total-badges-revoked) u1))
    (ok true)
  )
)

;; Public functions - Badge Holder

(define-public (transfer-badge (badge-id uint) (recipient principal))
  (let
    (
      (badge-data (unwrap! (map-get? badges { badge-id: badge-id }) err-badge-not-found))
      (current-owner (get owner badge-data))
    )
    (asserts! (is-eq tx-sender current-owner) err-not-badge-owner)
    (asserts! (not (get revoked badge-data)) err-badge-revoked)
    (asserts! (not (is-eq recipient contract-owner)) err-invalid-recipient)
    (asserts! (not (is-eq recipient current-owner)) err-transfer-failed)
    (map-set badges
      { badge-id: badge-id }
      (merge badge-data { owner: recipient })
    )
    (decrement-owner-badge-count current-owner)
    (increment-owner-badge-count recipient)
    (record-transfer badge-id current-owner recipient)
    (ok true)
  )
)

;; title: skill-certification-platform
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


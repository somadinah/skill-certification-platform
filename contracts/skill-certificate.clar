;; Digital Skill Certification Platform
;; A decentralized system for issuing, validating, and managing skill certificates as NFTs

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-certificate-not-found (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-issuer (err u104))
(define-constant err-certificate-revoked (err u105))
(define-constant err-invalid-proficiency (err u106))
(define-constant err-self-endorsement (err u107))
(define-constant err-already-endorsed (err u108))
(define-constant err-insufficient-reputation (err u109))
(define-constant err-not-certificate-owner (err u110))
(define-constant err-transfer-not-allowed (err u111))
(define-constant err-invalid-category (err u112))

;; Proficiency levels
(define-constant proficiency-beginner u1)
(define-constant proficiency-intermediate u2)
(define-constant proficiency-advanced u3)
(define-constant proficiency-expert u4)
(define-constant proficiency-master u5)

;; Issuer types
(define-constant issuer-type-peer u1)
(define-constant issuer-type-institution u2)
(define-constant issuer-type-expert u3)

;; Minimum reputation for endorsement
(define-constant min-endorsement-reputation u10)

;; Data Variables
(define-data-var certificate-nonce uint u0)
(define-data-var issuer-nonce uint u0)
(define-data-var total-certificates-issued uint u0)
(define-data-var total-endorsements-given uint u0)
(define-data-var platform-fee uint u1000000) ;; 1 STX in microSTX

;; Data Maps

;; Certificate NFT data structure
(define-map certificates
  uint
  {
    owner: principal,
    issuer: principal,
    skill-name: (string-ascii 100),
    proficiency-level: uint,
    category: (string-ascii 50),
    issued-at: uint,
    is-revoked: bool,
    revoked-at: (optional uint),
    revocation-reason: (optional (string-ascii 200)),
    endorsement-count: uint,
    description: (string-ascii 500),
    metadata-uri: (optional (string-ascii 256))
  }
)

;; Authorized issuers registry
(define-map authorized-issuers
  principal
  {
    name: (string-ascii 100),
    issuer-type: uint,
    trust-score: uint,
    certificates-issued: uint,
    registered-at: uint,
    is-active: bool,
    website: (optional (string-ascii 200)),
    description: (optional (string-ascii 500))
  }
)

;; User reputation tracking
(define-map user-reputation
  principal
  {
    reputation-score: uint,
    certificates-earned: uint,
    endorsements-received: uint,
    endorsements-given: uint,
    certificates-issued: uint
  }
)

;; Certificate endorsements
(define-map certificate-endorsements
  { certificate-id: uint, endorser: principal }
  {
    endorsed-at: uint,
    endorser-reputation: uint,
    comment: (optional (string-ascii 256))
  }
)

;; User certificate portfolio
(define-map user-certificates
  { owner: principal, certificate-id: uint }
  bool
)

;; Certificate ownership lookup
(define-map certificate-owner
  uint
  principal
)

;; Skill category tracking
(define-map skill-categories
  (string-ascii 50)
  {
    total-certificates: uint,
    is-active: bool
  }
)

;; Certificate transfer approvals
(define-map transfer-approvals
  { certificate-id: uint, from: principal, to: principal }
  bool
)

;; Private Functions

(define-private (increment-certificate-nonce)
  (let ((current-nonce (var-get certificate-nonce)))
    (var-set certificate-nonce (+ current-nonce u1))
    current-nonce
  )
)

(define-private (increment-issuer-nonce)
  (let ((current-nonce (var-get issuer-nonce)))
    (var-set issuer-nonce (+ current-nonce u1))
    current-nonce
  )
)

(define-private (is-valid-proficiency (level uint))
  (and (>= level proficiency-beginner) (<= level proficiency-master))
)

(define-private (calculate-trust-weight (issuer-type uint))
  (if (is-eq issuer-type issuer-type-institution)
    u50
    (if (is-eq issuer-type issuer-type-expert)
      u30
      u10
    )
  )
)

;; Read-Only Functions

(define-read-only (get-certificate (certificate-id uint))
  (map-get? certificates certificate-id)
)

(define-read-only (get-certificate-owner (certificate-id uint))
  (map-get? certificate-owner certificate-id)
)

(define-read-only (get-issuer-info (issuer principal))
  (map-get? authorized-issuers issuer)
)

(define-read-only (get-user-reputation (user principal))
  (default-to
    {
      reputation-score: u0,
      certificates-earned: u0,
      endorsements-received: u0,
      endorsements-given: u0,
      certificates-issued: u0
    }
    (map-get? user-reputation user)
  )
)

(define-read-only (get-endorsement (certificate-id uint) (endorser principal))
  (map-get? certificate-endorsements { certificate-id: certificate-id, endorser: endorser })
)

(define-read-only (has-user-certificate (owner principal) (certificate-id uint))
  (default-to false (map-get? user-certificates { owner: owner, certificate-id: certificate-id }))
)

(define-read-only (get-skill-category (category (string-ascii 50)))
  (map-get? skill-categories category)
)

(define-read-only (get-total-certificates)
  (var-get total-certificates-issued)
)

(define-read-only (get-total-endorsements)
  (var-get total-endorsements-given)
)

(define-read-only (get-platform-fee)
  (var-get platform-fee)
)

(define-read-only (is-certificate-valid (certificate-id uint))
  (match (get-certificate certificate-id)
    cert (not (get is-revoked cert))
    false
  )
)

(define-read-only (verify-certificate-authenticity (certificate-id uint) (expected-owner principal))
  (match (get-certificate certificate-id)
    cert
      (ok {
        is-valid: (and (is-eq (get owner cert) expected-owner) (not (get is-revoked cert))),
        owner: (get owner cert),
        issuer: (get issuer cert),
        skill-name: (get skill-name cert),
        proficiency-level: (get proficiency-level cert),
        endorsement-count: (get endorsement-count cert),
        issued-at: (get issued-at cert)
      })
    (err err-certificate-not-found)
  )
)

;; Public Functions

;; Register as an authorized issuer
(define-public (register-issuer (name (string-ascii 100)) (issuer-type uint) (website (optional (string-ascii 200))) (description (optional (string-ascii 500))))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? authorized-issuers caller)) (err err-already-exists))
    (asserts! (or (is-eq issuer-type issuer-type-peer) 
                  (is-eq issuer-type issuer-type-institution) 
                  (is-eq issuer-type issuer-type-expert)) 
              (err err-not-authorized))
    
    (map-set authorized-issuers
      caller
      {
        name: name,
        issuer-type: issuer-type,
        trust-score: (calculate-trust-weight issuer-type),
        certificates-issued: u0,
        registered-at: stacks-block-height,
        is-active: true,
        website: website,
        description: description
      }
    )
    (ok true)
  )
)

;; Mint a new skill certificate
(define-public (mint-certificate 
  (recipient principal) 
  (skill-name (string-ascii 100)) 
  (proficiency-level uint) 
  (category (string-ascii 50)) 
  (description (string-ascii 500))
  (metadata-uri (optional (string-ascii 256))))
  (let
    (
      (certificate-id (increment-certificate-nonce))
      (issuer tx-sender)
      (issuer-data (unwrap! (map-get? authorized-issuers issuer) (err err-invalid-issuer)))
    )
    (asserts! (get is-active issuer-data) (err err-not-authorized))
    (asserts! (is-valid-proficiency proficiency-level) (err err-invalid-proficiency))
    
    ;; Create certificate
    (map-set certificates
      certificate-id
      {
        owner: recipient,
        issuer: issuer,
        skill-name: skill-name,
        proficiency-level: proficiency-level,
        category: category,
        issued-at: stacks-block-height,
        is-revoked: false,
        revoked-at: none,
        revocation-reason: none,
        endorsement-count: u0,
        description: description,
        metadata-uri: metadata-uri
      }
    )
    
    ;; Set ownership
    (map-set certificate-owner certificate-id recipient)
    (map-set user-certificates { owner: recipient, certificate-id: certificate-id } true)
    
    ;; Update issuer stats
    (map-set authorized-issuers
      issuer
      (merge issuer-data { certificates-issued: (+ (get certificates-issued issuer-data) u1) })
    )
    
    ;; Update recipient reputation
    (let
      (
        (recipient-rep (get-user-reputation recipient))
      )
      (map-set user-reputation
        recipient
        (merge recipient-rep 
          { 
            certificates-earned: (+ (get certificates-earned recipient-rep) u1),
            reputation-score: (+ (get reputation-score recipient-rep) u5)
          }
        )
      )
    )
    
    ;; Update category stats
    (match (map-get? skill-categories category)
      existing-category
        (map-set skill-categories
          category
          (merge existing-category { total-certificates: (+ (get total-certificates existing-category) u1) })
        )
      (map-set skill-categories
        category
        { total-certificates: u1, is-active: true }
      )
    )
    
    ;; Increment global counter
    (var-set total-certificates-issued (+ (var-get total-certificates-issued) u1))
    
    (ok certificate-id)
  )
)

;; Endorse a certificate
(define-public (endorse-certificate (certificate-id uint) (comment (optional (string-ascii 256))))
  (let
    (
      (endorser tx-sender)
      (cert (unwrap! (map-get? certificates certificate-id) (err err-certificate-not-found)))
      (endorser-rep (get-user-reputation endorser))
    )
    (asserts! (not (get is-revoked cert)) (err err-certificate-revoked))
    (asserts! (not (is-eq endorser (get owner cert))) (err err-self-endorsement))
    (asserts! (is-none (map-get? certificate-endorsements { certificate-id: certificate-id, endorser: endorser })) 
              (err err-already-endorsed))
    (asserts! (>= (get reputation-score endorser-rep) min-endorsement-reputation) 
              (err err-insufficient-reputation))
    
    ;; Record endorsement
    (map-set certificate-endorsements
      { certificate-id: certificate-id, endorser: endorser }
      {
        endorsed-at: stacks-block-height,
        endorser-reputation: (get reputation-score endorser-rep),
        comment: comment
      }
    )
    
    ;; Update certificate endorsement count
    (map-set certificates
      certificate-id
      (merge cert { endorsement-count: (+ (get endorsement-count cert) u1) })
    )
    
    ;; Update certificate owner reputation
    (let
      (
        (owner-rep (get-user-reputation (get owner cert)))
      )
      (map-set user-reputation
        (get owner cert)
        (merge owner-rep 
          { 
            endorsements-received: (+ (get endorsements-received owner-rep) u1),
            reputation-score: (+ (get reputation-score owner-rep) u3)
          }
        )
      )
    )
    
    ;; Update endorser stats
    (map-set user-reputation
      endorser
      (merge endorser-rep 
        { 
          endorsements-given: (+ (get endorsements-given endorser-rep) u1),
          reputation-score: (+ (get reputation-score endorser-rep) u1)
        }
      )
    )
    
    (var-set total-endorsements-given (+ (var-get total-endorsements-given) u1))
    
    (ok true)
  )
)

;; Revoke a certificate
(define-public (revoke-certificate (certificate-id uint) (reason (string-ascii 200)))
  (let
    (
      (cert (unwrap! (map-get? certificates certificate-id) (err err-certificate-not-found)))
      (caller tx-sender)
    )
    (asserts! (is-eq caller (get issuer cert)) (err err-not-authorized))
    (asserts! (not (get is-revoked cert)) (err err-certificate-revoked))
    
    (map-set certificates
      certificate-id
      (merge cert 
        { 
          is-revoked: true,
          revoked-at: (some stacks-block-height),
          revocation-reason: (some reason)
        }
      )
    )
    
    (ok true)
  )
)

;; Transfer certificate to another user
(define-public (transfer-certificate (certificate-id uint) (new-owner principal))
  (let
    (
      (cert (unwrap! (map-get? certificates certificate-id) (err err-certificate-not-found)))
      (current-owner (get owner cert))
    )
    (asserts! (is-eq tx-sender current-owner) (err err-not-certificate-owner))
    (asserts! (not (get is-revoked cert)) (err err-certificate-revoked))
    
    ;; Update certificate owner
    (map-set certificates
      certificate-id
      (merge cert { owner: new-owner })
    )
    
    ;; Update ownership mappings
    (map-set certificate-owner certificate-id new-owner)
    (map-delete user-certificates { owner: current-owner, certificate-id: certificate-id })
    (map-set user-certificates { owner: new-owner, certificate-id: certificate-id } true)
    
    ;; Update reputation
    (let
      (
        (old-owner-rep (get-user-reputation current-owner))
        (new-owner-rep (get-user-reputation new-owner))
      )
      (map-set user-reputation
        current-owner
        (merge old-owner-rep { certificates-earned: (- (get certificates-earned old-owner-rep) u1) })
      )
      (map-set user-reputation
        new-owner
        (merge new-owner-rep { certificates-earned: (+ (get certificates-earned new-owner-rep) u1) })
      )
    )
    
    (ok true)
  )
)

;; Deactivate issuer status
(define-public (deactivate-issuer)
  (let
    (
      (issuer tx-sender)
      (issuer-data (unwrap! (map-get? authorized-issuers issuer) (err err-invalid-issuer)))
    )
    (map-set authorized-issuers
      issuer
      (merge issuer-data { is-active: false })
    )
    (ok true)
  )
)

;; Reactivate issuer status
(define-public (reactivate-issuer)
  (let
    (
      (issuer tx-sender)
      (issuer-data (unwrap! (map-get? authorized-issuers issuer) (err err-invalid-issuer)))
    )
    (map-set authorized-issuers
      issuer
      (merge issuer-data { is-active: true })
    )
    (ok true)
  )
)

;; Update platform fee (owner only)
(define-public (update-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set platform-fee new-fee)
    (ok true)
  )
)

;; title: skill-certificate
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


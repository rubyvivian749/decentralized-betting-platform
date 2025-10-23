;; Betting Pool Contract
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-BET-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-PLACED (err u102))
(define-constant ERR-BET-CLOSED (err u103))
(define-constant ERR-INVALID-AMOUNT (err u104))
(define-constant ERR-NOT-RESOLVED (err u105))

(define-constant STATUS-OPEN u0)
(define-constant STATUS-CLOSED u1)
(define-constant STATUS-RESOLVED u2)

(define-data-var bet-nonce uint u0)

(define-map bets
  { bet-id: uint }
  {
    creator: principal,
    description: (string-ascii 200),
    total-pool: uint,
    outcome-a-pool: uint,
    outcome-b-pool: uint,
    winning-outcome: (optional bool),
    status: uint,
    created-at: uint,
    close-time: uint
  }
)

(define-map user-bets
  { bet-id: uint, user: principal }
  {
    amount: uint,
    outcome: bool,
    claimed: bool
  }
)

(define-read-only (get-bet (bet-id uint))
  (map-get? bets { bet-id: bet-id })
)

(define-read-only (get-user-bet (bet-id uint) (user principal))
  (map-get? user-bets { bet-id: bet-id, user: user })
)

(define-public (create-bet (description (string-ascii 200)) (close-blocks uint))
  (let
    ((new-id (+ (var-get bet-nonce) u1)))
    (map-set bets
      { bet-id: new-id }
      {
        creator: tx-sender,
        description: description,
        total-pool: u0,
        outcome-a-pool: u0,
        outcome-b-pool: u0,
        winning-outcome: none,
        status: STATUS-OPEN,
        created-at: block-height,
        close-time: (+ block-height close-blocks)
      }
    )
    (var-set bet-nonce new-id)
    (ok new-id)
  )
)

(define-public (place-bet (bet-id uint) (outcome bool) (amount uint))
  (let
    (
      (bet (unwrap! (get-bet bet-id) ERR-BET-NOT-FOUND))
    )
    (asserts! (is-eq (get status bet) STATUS-OPEN) ERR-BET-CLOSED)
    (asserts! (< block-height (get close-time bet)) ERR-BET-CLOSED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (is-none (get-user-bet bet-id tx-sender)) ERR-ALREADY-PLACED)
    
    (map-set user-bets
      { bet-id: bet-id, user: tx-sender }
      {
        amount: amount,
        outcome: outcome,
        claimed: false
      }
    )
    
    (map-set bets
      { bet-id: bet-id }
      (merge bet {
        total-pool: (+ (get total-pool bet) amount),
        outcome-a-pool: (if outcome (+ (get outcome-a-pool bet) amount) (get outcome-a-pool bet)),
        outcome-b-pool: (if outcome (get outcome-b-pool bet) (+ (get outcome-b-pool bet) amount))
      })
    )
    (ok true)
  )
)

(define-public (resolve-bet (bet-id uint) (winning-outcome bool))
  (let
    ((bet (unwrap! (get-bet bet-id) ERR-BET-NOT-FOUND)))
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER) (is-eq tx-sender (get creator bet))) ERR-NOT-AUTHORIZED)
    (asserts! (>= block-height (get close-time bet)) ERR-BET-CLOSED)
    (asserts! (is-eq (get status bet) STATUS-OPEN) ERR-BET-CLOSED)
    
    (map-set bets
      { bet-id: bet-id }
      (merge bet {
        status: STATUS-RESOLVED,
        winning-outcome: (some winning-outcome)
      })
    )
    (ok true)
  )
)

(define-public (claim-winnings (bet-id uint))
  (let
    (
      (bet (unwrap! (get-bet bet-id) ERR-BET-NOT-FOUND))
      (user-bet (unwrap! (get-user-bet bet-id tx-sender) ERR-BET-NOT-FOUND))
      (winning-outcome (unwrap! (get winning-outcome bet) ERR-NOT-RESOLVED))
    )
    (asserts! (is-eq (get status bet) STATUS-RESOLVED) ERR-NOT-RESOLVED)
    (asserts! (not (get claimed user-bet)) ERR-ALREADY-PLACED)
    (asserts! (is-eq (get outcome user-bet) winning-outcome) ERR-NOT-AUTHORIZED)
    
    (let
      (
        (winning-pool (if winning-outcome (get outcome-a-pool bet) (get outcome-b-pool bet)))
        (user-share (/ (* (get amount user-bet) (get total-pool bet)) winning-pool))
      )
      (map-set user-bets
        { bet-id: bet-id, user: tx-sender }
        (merge user-bet { claimed: true })
      )
      (ok user-share)
    )
  )
)

(define-public (close-bet (bet-id uint))
  (let
    ((bet (unwrap! (get-bet bet-id) ERR-BET-NOT-FOUND)))
    (asserts! (>= block-height (get close-time bet)) ERR-BET-CLOSED)
    (asserts! (is-eq (get status bet) STATUS-OPEN) ERR-BET-CLOSED)
    
    (map-set bets
      { bet-id: bet-id }
      (merge bet { status: STATUS-CLOSED })
    )
    (ok true)
  )
)


;; title: betting-pool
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


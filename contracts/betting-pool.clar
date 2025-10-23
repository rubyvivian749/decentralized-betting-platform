;; betting-pool
;; Manages bet creation, collects stakes in escrow, verifies outcomes through oracles, and distributes winnings

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-not-authorized (err u104))
(define-constant err-bet-closed (err u105))
(define-constant err-bet-settled (err u106))
(define-constant err-bet-not-settled (err u107))
(define-constant err-invalid-outcome (err u108))
(define-constant err-insufficient-stake (err u109))
(define-constant err-already-matched (err u110))
(define-constant err-bet-expired (err u111))
(define-constant err-not-oracle (err u112))

;; Bet status constants
(define-constant status-open u1)
(define-constant status-matched u2)
(define-constant status-settled u3)
(define-constant status-cancelled u4)

;; Outcome constants
(define-constant outcome-pending u0)
(define-constant outcome-side-a-wins u1)
(define-constant outcome-side-b-wins u2)
(define-constant outcome-draw u3)

;; Data Variables
(define-data-var bet-nonce uint u0)
(define-data-var total-bets-created uint u0)
(define-data-var total-volume uint u0)
(define-data-var platform-fee-percentage uint u2)

;; Data Maps
(define-map bets
    uint
    {
        creator: principal,
        matcher: (optional principal),
        event-id: (string-ascii 100),
        stake-amount: uint,
        odds-numerator: uint,
        odds-denominator: uint,
        creator-side: (string-ascii 50),
        expiry-block: uint,
        status: uint,
        outcome: uint,
        created-at: uint,
        settled-at: (optional uint)
    }
)

(define-map oracles
    principal
    {
        name: (string-ascii 50),
        active: bool,
        total-verifications: uint
    }
)

(define-map event-outcomes
    (string-ascii 100)
    {
        outcome: uint,
        verified-by: principal,
        verified-at: uint
    }
)

(define-map user-bets
    principal
    (list 1000 uint)
)

(define-map user-stats
    principal
    {
        total-bets: uint,
        total-won: uint,
        total-lost: uint,
        total-winnings: uint
    }
)

;; Private Functions

(define-private (calculate-payout (stake uint) (odds-num uint) (odds-denom uint))
    (/ (* stake odds-num) odds-denom)
)

(define-private (calculate-platform-fee (amount uint))
    (/ (* amount (var-get platform-fee-percentage)) u100)
)

(define-private (add-bet-to-user (user principal) (bet-id uint))
    (let
        (
            (current-bets (default-to (list) (map-get? user-bets user)))
        )
        (map-set user-bets user (unwrap-panic (as-max-len? (append current-bets bet-id) u1000)))
    )
)

(define-private (update-user-stats-win (user principal) (winnings uint))
    (let
        (
            (stats (default-to 
                {total-bets: u0, total-won: u0, total-lost: u0, total-winnings: u0}
                (map-get? user-stats user)
            ))
        )
        (map-set user-stats user {
            total-bets: (+ (get total-bets stats) u1),
            total-won: (+ (get total-won stats) u1),
            total-lost: (get total-lost stats),
            total-winnings: (+ (get total-winnings stats) winnings)
        })
    )
)

(define-private (update-user-stats-loss (user principal))
    (let
        (
            (stats (default-to 
                {total-bets: u0, total-won: u0, total-lost: u0, total-winnings: u0}
                (map-get? user-stats user)
            ))
        )
        (map-set user-stats user {
            total-bets: (+ (get total-bets stats) u1),
            total-won: (get total-won stats),
            total-lost: (+ (get total-lost stats) u1),
            total-winnings: (get total-winnings stats)
        })
    )
)

;; Public Functions

;; Register oracle
(define-public (register-oracle (oracle principal) (name (string-ascii 50)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-none (map-get? oracles oracle)) err-already-exists)
        (ok (map-set oracles oracle {
            name: name,
            active: true,
            total-verifications: u0
        }))
    )
)

;; Create a new bet
(define-public (create-bet (event-id (string-ascii 100)) (stake-amount uint) 
                          (odds-num uint) (odds-denom uint) 
                          (creator-side (string-ascii 50)) (expiry-block uint))
    (let
        (
            (bet-id (+ (var-get bet-nonce) u1))
        )
        (asserts! (> stake-amount u0) err-invalid-amount)
        (asserts! (> odds-num u0) err-invalid-amount)
        (asserts! (> odds-denom u0) err-invalid-amount)
        (asserts! (> expiry-block block-height) err-invalid-amount)
        
        (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
        
        (map-set bets bet-id {
            creator: tx-sender,
            matcher: none,
            event-id: event-id,
            stake-amount: stake-amount,
            odds-numerator: odds-num,
            odds-denominator: odds-denom,
            creator-side: creator-side,
            expiry-block: expiry-block,
            status: status-open,
            outcome: outcome-pending,
            created-at: block-height,
            settled-at: none
        })
        
        (add-bet-to-user tx-sender bet-id)
        (var-set bet-nonce bet-id)
        (var-set total-bets-created (+ (var-get total-bets-created) u1))
        (var-set total-volume (+ (var-get total-volume) stake-amount))
        
        (ok bet-id)
    )
)

;; Match an existing bet
(define-public (match-bet (bet-id uint))
    (let
        (
            (bet (unwrap! (map-get? bets bet-id) err-not-found))
            (required-stake (calculate-payout (get stake-amount bet) (get odds-numerator bet) (get odds-denominator bet)))
        )
        (asserts! (is-eq (get status bet) status-open) err-bet-closed)
        (asserts! (< block-height (get expiry-block bet)) err-bet-expired)
        (asserts! (not (is-eq tx-sender (get creator bet))) err-not-authorized)
        
        (try! (stx-transfer? required-stake tx-sender (as-contract tx-sender)))
        
        (map-set bets bet-id (merge bet {
            matcher: (some tx-sender),
            status: status-matched
        }))
        
        (add-bet-to-user tx-sender bet-id)
        (var-set total-volume (+ (var-get total-volume) required-stake))
        
        (ok true)
    )
)

;; Oracle verifies event outcome
(define-public (verify-outcome (event-id (string-ascii 100)) (outcome uint))
    (let
        (
            (oracle-data (unwrap! (map-get? oracles tx-sender) err-not-oracle))
        )
        (asserts! (get active oracle-data) err-not-authorized)
        (asserts! (or (is-eq outcome outcome-side-a-wins) 
                     (or (is-eq outcome outcome-side-b-wins) 
                         (is-eq outcome outcome-draw))) err-invalid-outcome)
        
        (map-set event-outcomes event-id {
            outcome: outcome,
            verified-by: tx-sender,
            verified-at: block-height
        })
        
        (map-set oracles tx-sender (merge oracle-data {
            total-verifications: (+ (get total-verifications oracle-data) u1)
        }))
        
        (ok true)
    )
)

;; Settle bet and distribute winnings
(define-public (settle-bet (bet-id uint))
    (let
        (
            (bet (unwrap! (map-get? bets bet-id) err-not-found))
            (event-outcome (unwrap! (map-get? event-outcomes (get event-id bet)) err-not-found))
            (total-pool (+ (get stake-amount bet) 
                          (calculate-payout (get stake-amount bet) (get odds-numerator bet) (get odds-denominator bet))))
            (platform-fee (calculate-platform-fee total-pool))
            (net-pool (- total-pool platform-fee))
        )
        (asserts! (is-eq (get status bet) status-matched) err-bet-not-settled)
        (asserts! (not (is-eq (get outcome event-outcome) outcome-pending)) err-invalid-outcome)
        
        (if (is-eq (get outcome event-outcome) outcome-side-a-wins)
            (begin
                (try! (as-contract (stx-transfer? net-pool tx-sender (get creator bet))))
                (update-user-stats-win (get creator bet) net-pool)
                (update-user-stats-loss (unwrap-panic (get matcher bet)))
            )
            (if (is-eq (get outcome event-outcome) outcome-side-b-wins)
                (begin
                    (try! (as-contract (stx-transfer? net-pool tx-sender (unwrap-panic (get matcher bet)))))
                    (update-user-stats-win (unwrap-panic (get matcher bet)) net-pool)
                    (update-user-stats-loss (get creator bet))
                )
                (begin
                    (try! (as-contract (stx-transfer? (get stake-amount bet) tx-sender (get creator bet))))
                    (try! (as-contract (stx-transfer? 
                        (calculate-payout (get stake-amount bet) (get odds-numerator bet) (get odds-denominator bet))
                        tx-sender 
                        (unwrap-panic (get matcher bet)))))
                )
            )
        )
        
        (map-set bets bet-id (merge bet {
            status: status-settled,
            outcome: (get outcome event-outcome),
            settled-at: (some block-height)
        }))
        
        (ok true)
    )
)

;; Cancel bet if not matched before expiry
(define-public (cancel-bet (bet-id uint))
    (let
        (
            (bet (unwrap! (map-get? bets bet-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get creator bet)) err-not-authorized)
        (asserts! (is-eq (get status bet) status-open) err-bet-closed)
        (asserts! (>= block-height (get expiry-block bet)) err-not-authorized)
        
        (try! (as-contract (stx-transfer? (get stake-amount bet) tx-sender (get creator bet))))
        
        (map-set bets bet-id (merge bet {
            status: status-cancelled
        }))
        
        (ok true)
    )
)

;; Update oracle status
(define-public (update-oracle-status (oracle principal) (active bool))
    (let
        (
            (oracle-data (unwrap! (map-get? oracles oracle) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set oracles oracle (merge oracle-data {active: active})))
    )
)

;; Read-only Functions

(define-read-only (get-bet (bet-id uint))
    (ok (map-get? bets bet-id))
)

(define-read-only (get-oracle (oracle principal))
    (ok (map-get? oracles oracle))
)

(define-read-only (get-event-outcome (event-id (string-ascii 100)))
    (ok (map-get? event-outcomes event-id))
)

(define-read-only (get-user-bets (user principal))
    (ok (map-get? user-bets user))
)

(define-read-only (get-user-stats (user principal))
    (ok (map-get? user-stats user))
)

(define-read-only (get-total-bets)
    (ok (var-get total-bets-created))
)

(define-read-only (get-total-volume)
    (ok (var-get total-volume))
)

(define-read-only (calculate-required-stake (stake uint) (odds-num uint) (odds-denom uint))
    (ok (calculate-payout stake odds-num odds-denom))
)

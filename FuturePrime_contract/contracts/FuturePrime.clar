;; title: FuturePrime
;; version: 1.0.0
;; summary: Cross-chain AMM pool for synthetic Bitcoin perpetual futures
;; description: Provides liquidity for synthetic Bitcoin perpetual futures and related derivatives on Stacks

;; traits
;;

;; token definitions
(define-fungible-token lp-token)
(define-fungible-token synth-btc)

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-insufficient-balance (err u101))
(define-constant err-invalid-amount (err u102))
(define-constant err-pool-empty (err u103))
(define-constant err-slippage-exceeded (err u104))
(define-constant err-position-not-found (err u105))
(define-constant err-insufficient-collateral (err u106))
(define-constant err-invalid-leverage (err u107))
(define-constant err-position-liquidatable (err u108))
(define-constant err-not-liquidatable (err u109))
(define-constant err-paused (err u110))
(define-constant err-zero-amount (err u111))

;; Protocol parameters
(define-constant max-leverage u100) ;; 100x max leverage
(define-constant liquidation-threshold u800) ;; 80% threshold (800/1000)
(define-constant protocol-fee u30) ;; 0.3% fee (30/10000)
(define-constant funding-rate-interval u144) ;; ~1 day in blocks
(define-constant precision u1000000) ;; 6 decimal precision

;; data vars
(define-data-var pool-stx-balance uint u0)
(define-data-var pool-synth-balance uint u0)
(define-data-var total-lp-supply uint u0)
(define-data-var oracle-price uint u50000000000) ;; Initial BTC price: $50,000 with 6 decimals
(define-data-var funding-rate int 0) ;; Funding rate (can be positive or negative)
(define-data-var last-funding-block uint u0)
(define-data-var total-long-open-interest uint u0)
(define-data-var total-short-open-interest uint u0)
(define-data-var is-paused bool false)
(define-data-var position-nonce uint u0)

;; data maps
(define-map liquidity-providers
    principal
    { lp-tokens: uint, deposited-stx: uint }
)

(define-map perpetual-positions
    uint
    {
        owner: principal,
        is-long: bool,
        size: uint,
        collateral: uint,
        entry-price: uint,
        leverage: uint,
        last-funding-payment: uint
    }
)

(define-map user-positions
    principal
    (list 50 uint)
)

(define-map cross-chain-bridges
    principal
    { enabled: bool, chain-id: uint }
)

;; private functions

(define-private (min (a uint) (b uint))
    (if (<= a b) a b)
)

(define-private (max (a uint) (b uint))
    (if (>= a b) a b)
)

(define-private (abs-int (value int))
    (if (< value 0)
        (to-uint (* value -1))
        (to-uint value)
    )
)

(define-private (calculate-fee (amount uint))
    (/ (* amount protocol-fee) u10000)
)

(define-private (get-k-constant)
    (* (var-get pool-stx-balance) (var-get pool-synth-balance))
)

(define-private (calculate-output-amount (input-amount uint) (input-reserve uint) (output-reserve uint))
    (let (
        (input-with-fee (- input-amount (calculate-fee input-amount)))
        (numerator (* input-with-fee output-reserve))
        (denominator (+ input-reserve input-with-fee))
    )
        (/ numerator denominator)
    )
)

(define-private (calculate-position-value (position-id uint))
    (match (map-get? perpetual-positions position-id)
        position
        (let (
            (current-price (var-get oracle-price))
            (entry-price (get entry-price position))
            (size (get size position))
            (is-long (get is-long position))
            (pnl (if is-long
                    (if (>= current-price entry-price)
                        (/ (* size (- current-price entry-price)) entry-price)
                        u0)
                    (if (<= current-price entry-price)
                        (/ (* size (- entry-price current-price)) entry-price)
                        u0)))
            (loss (if is-long
                    (if (< current-price entry-price)
                        (/ (* size (- entry-price current-price)) entry-price)
                        u0)
                    (if (> current-price entry-price)
                        (/ (* size (- current-price entry-price)) entry-price)
                        u0)))
        )
            (if (>= (+ (get collateral position) pnl) loss)
                (ok (- (+ (get collateral position) pnl) loss))
                (ok u0))
        )
        err-position-not-found
    )
)

(define-private (is-position-liquidatable (position-id uint))
    (match (map-get? perpetual-positions position-id)
        position
        (let (
            (collateral (get collateral position))
            (maintenance-margin (/ (* collateral liquidation-threshold) u1000))
        )
            (match (calculate-position-value position-id)
                value (ok (< value maintenance-margin))
                error (err error)
            )
        )
        err-position-not-found
    )
)

(define-private (add-position-to-user (user principal) (position-id uint))
    (let (
        (current-positions (default-to (list) (map-get? user-positions user)))
    )
        (map-set user-positions user (unwrap! (as-max-len? (append current-positions position-id) u50) false))
        true
    )
)

;; public functions

;; Add liquidity to the pool
(define-public (add-liquidity (stx-amount uint))
    (begin
        (asserts! (not (var-get is-paused)) err-paused)
        (asserts! (> stx-amount u0) err-zero-amount)

        (let (
            (current-stx (var-get pool-stx-balance))
            (current-synth (var-get pool-synth-balance))
            (lp-to-mint (if (is-eq (var-get total-lp-supply) u0)
                            stx-amount
                            (/ (* stx-amount (var-get total-lp-supply)) current-stx)))
            (synth-to-add (if (is-eq current-stx u0)
                              stx-amount
                              (/ (* stx-amount current-synth) current-stx)))
        )
            ;; Transfer STX to contract
            (try! (stx-transfer? stx-amount tx-sender (as-contract tx-sender)))

            ;; Mint LP tokens
            (try! (ft-mint? lp-token lp-to-mint tx-sender))

            ;; Mint synthetic BTC to pool
            (try! (ft-mint? synth-btc synth-to-add (as-contract tx-sender)))

            ;; Update state
            (var-set pool-stx-balance (+ current-stx stx-amount))
            (var-set pool-synth-balance (+ current-synth synth-to-add))
            (var-set total-lp-supply (+ (var-get total-lp-supply) lp-to-mint))

            ;; Update provider info
            (map-set liquidity-providers tx-sender
                (merge (default-to { lp-tokens: u0, deposited-stx: u0 } (map-get? liquidity-providers tx-sender))
                    { lp-tokens: (+ (get lp-tokens (default-to { lp-tokens: u0, deposited-stx: u0 } (map-get? liquidity-providers tx-sender))) lp-to-mint),
                      deposited-stx: (+ (get deposited-stx (default-to { lp-tokens: u0, deposited-stx: u0 } (map-get? liquidity-providers tx-sender))) stx-amount) }))

            (ok lp-to-mint)
        )
    )
)

;; Remove liquidity from the pool
(define-public (remove-liquidity (lp-amount uint))
    (begin
        (asserts! (not (var-get is-paused)) err-paused)
        (asserts! (> lp-amount u0) err-zero-amount)
        (asserts! (> (var-get total-lp-supply) u0) err-pool-empty)

        (let (
            (total-lp (var-get total-lp-supply))
            (stx-to-return (/ (* lp-amount (var-get pool-stx-balance)) total-lp))
            (synth-to-burn (/ (* lp-amount (var-get pool-synth-balance)) total-lp))
        )
            ;; Burn LP tokens
            (try! (ft-burn? lp-token lp-amount tx-sender))

            ;; Burn synthetic from pool
            (try! (as-contract (ft-burn? synth-btc synth-to-burn tx-sender)))

            ;; Transfer STX back to user
            (try! (as-contract (stx-transfer? stx-to-return tx-sender (get-caller))))

            ;; Update state
            (var-set pool-stx-balance (- (var-get pool-stx-balance) stx-to-return))
            (var-set pool-synth-balance (- (var-get pool-synth-balance) synth-to-burn))
            (var-set total-lp-supply (- total-lp lp-amount))

            (ok { stx-returned: stx-to-return, synth-burned: synth-to-burn })
        )
    )
)

;; Swap STX for synthetic BTC
(define-public (swap-stx-for-synth (stx-amount uint) (min-synth-out uint))
    (begin
        (asserts! (not (var-get is-paused)) err-paused)
        (asserts! (> stx-amount u0) err-zero-amount)
        (asserts! (> (var-get pool-synth-balance) u0) err-pool-empty)

        (let (
            (synth-out (calculate-output-amount stx-amount (var-get pool-stx-balance) (var-get pool-synth-balance)))
        )
            (asserts! (>= synth-out min-synth-out) err-slippage-exceeded)

            ;; Transfer STX to contract
            (try! (stx-transfer? stx-amount tx-sender (as-contract tx-sender)))

            ;; Transfer synth to user
            (try! (as-contract (ft-transfer? synth-btc synth-out tx-sender (get-caller))))

            ;; Update balances
            (var-set pool-stx-balance (+ (var-get pool-stx-balance) stx-amount))
            (var-set pool-synth-balance (- (var-get pool-synth-balance) synth-out))

            (ok synth-out)
        )
    )
)

;; Swap synthetic BTC for STX
(define-public (swap-synth-for-stx (synth-amount uint) (min-stx-out uint))
    (begin
        (asserts! (not (var-get is-paused)) err-paused)
        (asserts! (> synth-amount u0) err-zero-amount)
        (asserts! (> (var-get pool-stx-balance) u0) err-pool-empty)

        (let (
            (stx-out (calculate-output-amount synth-amount (var-get pool-synth-balance) (var-get pool-stx-balance)))
        )
            (asserts! (>= stx-out min-stx-out) err-slippage-exceeded)

            ;; Transfer synth to contract
            (try! (ft-transfer? synth-btc synth-amount tx-sender (as-contract tx-sender)))

            ;; Transfer STX to user
            (try! (as-contract (stx-transfer? stx-out tx-sender (get-caller))))

            ;; Update balances
            (var-set pool-synth-balance (+ (var-get pool-synth-balance) synth-amount))
            (var-set pool-stx-balance (- (var-get pool-stx-balance) stx-out))

            (ok stx-out)
        )
    )
)

;; Open a perpetual futures position
(define-public (open-position (is-long bool) (collateral uint) (leverage uint))
    (begin
        (asserts! (not (var-get is-paused)) err-paused)
        (asserts! (> collateral u0) err-zero-amount)
        (asserts! (and (>= leverage u1) (<= leverage max-leverage)) err-invalid-leverage)

        (let (
            (position-size (* collateral leverage))
            (entry-price (var-get oracle-price))
            (new-position-id (var-get position-nonce))
        )
            ;; Transfer collateral
            (try! (stx-transfer? collateral tx-sender (as-contract tx-sender)))

            ;; Create position
            (map-set perpetual-positions new-position-id
                {
                    owner: tx-sender,
                    is-long: is-long,
                    size: position-size,
                    collateral: collateral,
                    entry-price: entry-price,
                    leverage: leverage,
                    last-funding-payment: stacks-block-height
                }
            )

            ;; Update user positions
            (add-position-to-user tx-sender new-position-id)

            ;; Update open interest
            (if is-long
                (var-set total-long-open-interest (+ (var-get total-long-open-interest) position-size))
                (var-set total-short-open-interest (+ (var-get total-short-open-interest) position-size))
            )

            ;; Increment nonce
            (var-set position-nonce (+ new-position-id u1))

            (ok new-position-id)
        )
    )
)

;; Close a perpetual futures position
(define-public (close-position (position-id uint))
    (begin
        (asserts! (not (var-get is-paused)) err-paused)

        (match (map-get? perpetual-positions position-id)
            position
            (begin
                (asserts! (is-eq (get owner position) tx-sender) err-owner-only)

                (let (
                    (pnl-result (try! (calculate-position-value position-id)))
                    (is-long (get is-long position))
                    (size (get size position))
                )
                    ;; Transfer remaining value to user
                    (if (> pnl-result u0)
                        (try! (as-contract (stx-transfer? pnl-result tx-sender (get owner position))))
                        true
                    )

                    ;; Update open interest
                    (if is-long
                        (var-set total-long-open-interest (- (var-get total-long-open-interest) size))
                        (var-set total-short-open-interest (- (var-get total-short-open-interest) size))
                    )

                    ;; Delete position
                    (map-delete perpetual-positions position-id)

                    (ok pnl-result)
                )
            )
            err-position-not-found
        )
    )
)

;; Liquidate an undercollateralized position
(define-public (liquidate-position (position-id uint))
    (begin
        (asserts! (not (var-get is-paused)) err-paused)

        (match (map-get? perpetual-positions position-id)
            position
            (let (
                (liquidatable (try! (is-position-liquidatable position-id)))
            )
                (asserts! liquidatable err-not-liquidatable)

                (let (
                    (remaining-value (try! (calculate-position-value position-id)))
                    (liquidation-reward (/ remaining-value u10)) ;; 10% to liquidator
                    (is-long (get is-long position))
                    (size (get size position))
                )
                    ;; Pay liquidator
                    (if (> liquidation-reward u0)
                        (try! (as-contract (stx-transfer? liquidation-reward tx-sender tx-sender)))
                        true
                    )

                    ;; Update open interest
                    (if is-long
                        (var-set total-long-open-interest (- (var-get total-long-open-interest) size))
                        (var-set total-short-open-interest (- (var-get total-short-open-interest) size))
                    )

                    ;; Delete position
                    (map-delete perpetual-positions position-id)

                    (ok liquidation-reward)
                )
            )
            err-position-not-found
        )
    )
)

;; Add collateral to existing position
(define-public (add-collateral (position-id uint) (amount uint))
    (begin
        (asserts! (not (var-get is-paused)) err-paused)
        (asserts! (> amount u0) err-zero-amount)

        (match (map-get? perpetual-positions position-id)
            position
            (begin
                (asserts! (is-eq (get owner position) tx-sender) err-owner-only)

                ;; Transfer additional collateral
                (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))

                ;; Update position
                (map-set perpetual-positions position-id
                    (merge position { collateral: (+ (get collateral position) amount) })
                )

                (ok true)
            )
            err-position-not-found
        )
    )
)

;; Owner functions

;; Update oracle price (would be called by oracle in production)
(define-public (update-oracle-price (new-price uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> new-price u0) err-invalid-amount)
        (var-set oracle-price new-price)
        (ok true)
    )
)

;; Update funding rate
(define-public (update-funding-rate (new-rate int))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set funding-rate new-rate)
        (var-set last-funding-block stacks-block-height)
        (ok true)
    )
)

;; Pause/unpause protocol
(define-public (set-paused (paused bool))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set is-paused paused)
        (ok true)
    )
)

;; Register cross-chain bridge
(define-public (register-bridge (bridge-address principal) (bridge-chain-id uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set cross-chain-bridges bridge-address { enabled: true, chain-id: bridge-chain-id })
        (ok true)
    )
)

;; read only functions

;; Get pool information
(define-read-only (get-pool-info)
    {
        stx-balance: (var-get pool-stx-balance),
        synth-balance: (var-get pool-synth-balance),
        total-lp-supply: (var-get total-lp-supply),
        oracle-price: (var-get oracle-price),
        funding-rate: (var-get funding-rate),
        long-open-interest: (var-get total-long-open-interest),
        short-open-interest: (var-get total-short-open-interest),
        is-paused: (var-get is-paused)
    }
)

;; Get position details
(define-read-only (get-position (position-id uint))
    (map-get? perpetual-positions position-id)
)

;; Get user's LP info
(define-read-only (get-lp-info (user principal))
    (map-get? liquidity-providers user)
)

;; Get user's positions
(define-read-only (get-user-positions (user principal))
    (default-to (list) (map-get? user-positions user))
)

;; Calculate swap output
(define-read-only (get-swap-quote (input-amount uint) (is-stx-to-synth bool))
    (if is-stx-to-synth
        (calculate-output-amount input-amount (var-get pool-stx-balance) (var-get pool-synth-balance))
        (calculate-output-amount input-amount (var-get pool-synth-balance) (var-get pool-stx-balance))
    )
)

;; Get current oracle price
(define-read-only (get-oracle-price)
    (var-get oracle-price)
)

;; Check if position is liquidatable
(define-read-only (check-liquidatable (position-id uint))
    (is-position-liquidatable position-id)
)

;; Get bridge info
(define-read-only (get-bridge-info (bridge-address principal))
    (map-get? cross-chain-bridges bridge-address)
)

;; Helper to get caller in as-contract context
(define-private (get-caller)
    tx-sender
)

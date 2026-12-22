# Stripe traps

- Webhook signature verification uses the endpoint secret and the raw request body, not
  parsed JSON. The webhook route is exempt from CSRF, and only that route. Verify before
  parsing.
- Webhooks are delivered at least once and can arrive out of order. Handlers must be safe
  to run twice, and must not assume `checkout.session.completed` arrives before
  `invoice.paid` or `customer.subscription.updated`.
- Idempotency keys on write calls (customer, PaymentIntent, checkout session) when the
  caller may retry.
- Stripe calls inside a database transaction: on rollback the charge still happened.
- Amounts in the smallest currency unit (cents), integer. Any float, any division, any
  rounding is a finding.
- Test vs live keys: config that could send live keys to a non-production environment or
  the reverse. Keys or webhook secrets committed anywhere, including fixtures.
- Subscription state machine: `active`, `trialing`, `past_due`, `unpaid`, `canceled`,
  `incomplete`, `incomplete_expired`, `paused`. Does the new code handle every one it can
  receive, and does it fail closed (deny access) on unknown?
- Coupons and promotion codes: `duration`, `max_redemptions`, `redeem_by` all applied? A
  "first N customers" coupon needs `max_redemptions` on the Stripe side, not just a counter
  in the app.
- Checkout and Customer Portal return URLs built from params (open redirect).
- API version pinned, and any change to it reviewed against the changelog for the objects
  the app reads.
- Prices vs plans; `unit_amount` is null for tiered and metered prices.

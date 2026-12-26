# Did My Order Go Through?

**Designing for a lost response in mobile apps** · A Swift and HTTP lab by [Kseniia Piskun](https://sessionize.com/kseniia-piskun/)

A customer taps **Place order**. The connection drops. Would you put a **Try again** button on that screen?

Run a real Swift client against a local Python server backed by SQLite. Each step launches a fresh client process. The only thing the new client knows about the previous attempt is the order it saved to disk.

## Run the experiment

Swift 6, Python 3.9+ and a loopback interface on macOS or Linux. No external libraries, API keys or payment services.

```sh
git clone https://github.com/kseniia-pskn/the-unhappy-path.git
cd the-unhappy-path
swift test
python3 demo.py
```

The demo builds the Swift executable, uses a temporary database and journal for each run and checks the outcomes. The server can drop the request before writing anything or commit the order and then drop the reply.

| What the Swift client sees | Lost before commit | Lost after commit |
| --- | --- | --- |
| First attempt | unknown | unknown |
| Actual orders at that point | **0** | **1** |
| Status service unavailable | unknown | unknown |
| Successful lookup after restart | absent | confirmed |
| Two forced replays with the original ID | 1 order | 1 order |
| Same ID, different item | 409 | 409 |

The replays deliberately stress the server. A real UI can stop after a confirmed lookup. An unavailable status service gives no evidence that an order is absent.

## The contract

- Save one stable operation ID and the intended item **before** making the request. Use that record after a restart.
- POST the order to `/orders/{id}`. A first commit returns 201. An identical replay returns 200. Reusing an ID with a different item returns 409.
- GET the same path to reconcile. In this single-store lab a 404 means the row is currently absent. Retry only with the same ID. A timeout, failed lookup or unreadable receipt leaves the outcome unknown.
- Keep a separate request token for UI updates. A stale callback must not overwrite a newer answer, even when the sequence is A → B → A.

[Swift journal, service and screen state](Sources/Checkout/Checkout.swift) · [Client process](Sources/OrderClient/main.swift) · [Fault injection and ledger](demo.py) · [Regression tests](Tests/CheckoutTests/CheckoutTests.swift)

## Optional SwiftUI walkthrough on macOS

1. Run `python3 demo.py --serve` in this folder. This mode keeps a local orders.sqlite3 file and listens only on 127.0.0.1 port 8765.
2. Create a macOS 13+ SwiftUI App in Xcode. Add this folder as a local Swift package and link the **Checkout** library to your app target.
3. Add [CheckoutDemo.swift](Examples/CheckoutDemo.swift) to the app target and show `CheckoutDemo()` inside the generated WindowGroup. For a sandboxed app, enable outgoing network connections. Use a local development target.
4. Select **Lose response**, quit, relaunch and **Check status**. Start a **New demo**, select **Lose request** and repeat. New demo forgets the local example and never deletes a server row.

The command-line experiment and six XCTest cases were tested with Swift 6.0.3 on Linux. The separate SwiftUI example requires an Apple SDK and has only been syntax-checked here.

## Limits

This lab assumes one writer per client journal, a single authoritative ledger and one item per purchase. Simulated faults close the connection on either side of the SQLite commit. The app has no real users or payments. A production design must also address authentication, concurrent writers, idempotency retention, eventual consistency and downstream side effects. One row in this table cannot guarantee a single external charge.

Related lab · [What an AI shopping agent may do](https://github.com/kseniia-pskn/ai-agent-action-evals)

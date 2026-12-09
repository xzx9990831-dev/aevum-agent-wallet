# AgentGuard

**A scoped-session payment wallet that lets an AI agent spend tUSD8 within owner-defined limits, with immediate revocation.**

AI agents need payment authority for purchases and services. Giving an agent an unrestricted owner key exposes the entire balance. AgentGuard gives the agent a separate key authorized for one session, with on-chain per-transaction and daily spending limits and an expiry time. The owner retains withdrawal and revocation authority.

Built for Aevum Builder Challenge #1 on **QDay Aevum Testnet**, chain ID **44005**. Only test assets are used.

- [Live demo dashboard](https://eggcloud.fun/aevum-agent-wallet/) - read-only on-chain dashboard: session limits, expiry, today's spending, wallet balance and Payment history with explorer links. (Also published via GitHub Pages, but that URL inherits an account-level custom-domain redirect to an unrelated site, so use this live link. The Docker route below is provided for self-hosting.)
- [Recorded real-chain demo](demo/last-run.json)
- [Deployment manifest](deployments.json)

## Architecture

```mermaid
flowchart LR
  Owner -->|createWallet| Factory[AgentWalletFactory]
  Factory -->|deploy and record| Wallet[AgentWallet]
  Owner -->|transfer deposit| Token[tUSD8 ERC-20]
  Token -->|balance| Wallet
  Owner -->|createSession / revokeSession / withdraw| Wallet
  Agent[AI agent session key] -->|pay within limits| Wallet
  Wallet -->|tUSD8 transfer| Merchant
  Wallet -->|Payment event| Audit[Explorer and dashboard]
```

### Contracts

- `src/AgentWallet.sol` fixes the owner and token at construction. Deposits are standard ERC-20 transfers into the wallet. Each session stores its agent, per-transaction limit, daily limit, expiry and active flag. `getSession` returns those fields and today's spending.
- `src/AgentWalletFactory.sol` deploys wallets for its callers, records `walletOf(owner)`, and emits `WalletCreated`. Owners can create another wallet. The mapping then points to the newest wallet and older wallets retain their original owner.

### Core flow

1. The owner creates a wallet through the factory and transfers tUSD8 into it.
2. The owner calls `createSession(agent, perTxLimit, dailyLimit, expiry)`. IDs start at 1 and are unique within each wallet.
3. The authorized agent calls `pay(sessionId, merchant, amount)`. The wallet checks existence, caller, active status, expiry, single-payment amount, cumulative daily spending, and available funds.
4. Successful payments transfer tUSD8 and emit `Payment(sessionId, agent, merchant, amount, timestamp)`. Spending updates before the token interaction and rolls back if the transfer fails.
5. The owner can revoke any session immediately or withdraw the remaining tUSD8. Expiry is strict, so `block.timestamp >= expiry` rejects payments.

Daily spending uses UTC-aligned Unix day buckets, `block.timestamp / 86400`. An unused day's counter is zero. Limits apply **per session**. Multiple active sessions have independent allowances and share the wallet balance.

## Security model

- The agent holds its own session key. Only the immutable owner can create or revoke sessions and withdraw funds.
- Each payment must satisfy the per-transaction limit and the session's cumulative daily limit.
- Sessions expire and can be revoked immediately. Every authorized payment is auditable through events and transaction receipts.
- The session permits payments to any merchant address. Merchant allowlists and owner-wide aggregate budgets are future product controls.
- The deployed wallet is bound to the specified standard tUSD8 token. Custom, fee-on-transfer, rebasing and callback tokens require additional review.
- The agent needs native tQDAY for transaction gas. The demo funds 0.003 tQDAY from the owner when necessary. A production relayer or smart-account paymaster can sponsor gas.
- Testnet prototype. An independent security audit is part of the production release process.

### Error reference

| Error | Human-readable meaning |
| --- | --- |
| `UnauthorizedOwner` | Only the wallet owner can perform this action. |
| `UnauthorizedAgent` | This key is unauthorized for the selected session. |
| `SessionNotFound` | The session ID has never been created. |
| `SessionInactive` | The owner has revoked the session. |
| `SessionExpired` | The session's expiry time has been reached. |
| `PerTxLimitExceeded` | The amount is zero or exceeds the single-payment limit. |
| `DailyLimitExceeded` | This payment would exceed the session's daily budget. |
| `InsufficientBalance` | The wallet has insufficient tUSD8 for the payment. |
| `TokenTransferFailed` | The ERC-20 transfer returned false. An ERC-20 revert also propagates its original reason. |
| `InvalidAddress` | The owner, token or session agent is the zero address. |
| `InvalidLimits` | The per-payment limit is zero, daily limit is smaller, or expiry is in the past/present. |

The factory rejects a zero token with `invalid token`.

## Testnet deployment

| Item | Address / value | Explorer |
| --- | --- | --- |
| Factory | `0xA227E70039A48CfDAA73dE6F479A1B41bbb2Bc0B` | [Contract](https://explorer-test.qday.info/address/0xA227E70039A48CfDAA73dE6F479A1B41bbb2Bc0B) |
| AgentWallet | `0xb1bBDBF0e8Eb62c4FfE0bc5d5F256C499F7C372c` | [Contract](https://explorer-test.qday.info/address/0xb1bBDBF0e8Eb62c4FfE0bc5d5F256C499F7C372c) |
| tUSD8, 6 decimals | `0x456569838f1d43009A91ebA4263147Afd7233483` | [Token](https://explorer-test.qday.info/address/0x456569838f1d43009A91ebA4263147Afd7233483) |
| Session | `1` | Single-payment 2 tUSD8, daily 3 tUSD8, expiry 30 days after setup |

The recorded demo leaves session 1 **revoked**, spending 3 tUSD8 that day, and a 1 tUSD8 wallet balance. The merchant received 3 tUSD8.

| Demo action | Result | Transaction |
| --- | --- | --- |
| Pay 1.5 tUSD8 | Success | [Payment 1](https://explorer-test.qday.info/tx/0x03a109fdef8e71a3b7c9b1023bd2ffdb243c340a74559af4133b4ebabbb2b385) |
| Try 2.5 tUSD8 | `PerTxLimitExceeded` | [Rejected](https://explorer-test.qday.info/tx/0x475408ae0b6bd4d0a3b341acb55d82859fa54ddf470f8715bcfcf49e2248eebf) |
| Pay 1.5 tUSD8 | Success | [Payment 2](https://explorer-test.qday.info/tx/0xfe975c22f3fd605264d669796da5ced7d6f73a4d9aa8e64de7a894abc0834d17) |
| Try 0.1 tUSD8 | `DailyLimitExceeded` | [Rejected](https://explorer-test.qday.info/tx/0x2f9a374851b8f774d25675790eb2e142eddc9c6d99269809b5df426b002cbd85) |
| Revoke session | Success | [Revocation](https://explorer-test.qday.info/tx/0xe4aaf42bfe2606088e97b1e12b7f8028cdbba249691b45a83c45d0ef7c6c2ae2) |
| Try 0.1 tUSD8 after revocation | `SessionInactive` | [Rejected](https://explorer-test.qday.info/tx/0x25368201af87515b57a4ec758f08cf96545cd8affc6ac7cc927310c200e1f80b) |

Explorer source verification is unavailable on this testnet. Solidity sources, compiler settings and deployment transactions are provided in this repository.

## Reproduce

### Prerequisites and environment

Use Foundry, Node.js 22, npm and Git. Solidity is pinned to 0.8.24, targeting Shanghai. All transactions use legacy type 0.

```bash
git clone https://github.com/xzx9990831-dev/aevum-agent-wallet.git
cd aevum-agent-wallet
forge install foundry-rs/forge-std@v1.12.0 --no-git
npm ci
forge test
export RPC=https://rpc-test.qday.info
```

Provide `OWNER_PRIVATE_KEY` and `AGENT_PRIVATE_KEY` through your shell or secret manager using funded **testnet-only** keys. `RPC` overrides the default endpoint. On the original Mac, scripts can read the owner's `private_key` from `~/aevum-test-wallet.json` and the agent's key from the second whitespace-separated field of `~/aevum-agent-wallet.txt`. These local files are excluded from Git. Never paste key values into tracked files, command output, or commits.

### Deploy and initialize a fresh example

```bash
forge create src/AgentWalletFactory.sol:AgentWalletFactory \
  --rpc-url "$RPC" --private-key "$OWNER_PRIVATE_KEY" \
  --legacy --broadcast \
  --constructor-args 0x456569838f1d43009A91ebA4263147Afd7233483

# Use the public address/hash printed by forge.
export FACTORY_ADDRESS=<deployed-factory-address>
export FACTORY_TX_HASH=<factory-deployment-transaction-hash>
node script/setup.mjs
```

The setup script creates a wallet, deposits 4 tUSD8, creates the 2/3 tUSD8 session with a 30-day expiry, and writes `deployments.json`. The owner needs at least 4 tUSD8 plus tQDAY gas. The original Mac's agent address is used by setup. For a different agent, supply the public address through `AGENT_ADDRESS`.

### Run the real-chain demo

```bash
node demo/run-demo.mjs
cp deployments.json web/deployments.json
cp demo/last-run.json web/last-run.json
```

The script creates a separate merchant wallet in `~/aevum-merchant-wallet.txt` with owner-only file permissions. It prints initial/final tUSD8 and tQDAY balances and explorer links, checks each expected error with a read-only simulation, and also broadcasts each rejected payment to preserve on-chain revert evidence. All transactions and outcomes are saved to `demo/last-run.json`. Successful completion prints `DEMO PASSED` and exits 0.

A complete run consumes 3 tUSD8 and permanently revokes its session. Reproduction therefore needs a fresh funded wallet/session, created by the setup command above, before another complete run. The original recorded run remains committed for inspection.

### Dashboard and Docker

```bash
node web/server.mjs
# Open http://localhost:8080

docker build -t agentguard .
docker run --rm -p 8080:8080 agentguard
# Open http://localhost:8080
```

The single HTML file uses ethers UMD from a pinned CDN version. It fetches `deployments.json` alongside the page, with embedded deployment constants as fallback for `file://`. HTTP serving also loads the recorded demo. Live RPC reads display session limits, expiry, status, today's spending, remaining daily allowance, wallet balance and Payment events with explorer links. The page requests no wallet connection.

GitHub Pages successfully builds the `gh-pages` branch. The account-level custom domain redirects the project URL to `eggcloud.fun`, which serves an unrelated existing site. The dashboard is therefore also hosted on the project server: https://eggcloud.fun/aevum-agent-wallet/ (verified live, HTTP 200, serves the dashboard plus deployments.json and last-run.json). The delivery Mac has no Docker CLI. A GitHub Actions Docker-build workflow could not be published because the authenticated OAuth token lacks the `workflow` scope. Docker build is therefore unverified. The same Node static server was run locally and returned the AgentGuard HTML over HTTP. Browser visual inspection was unavailable because the browser access host could not be reached. The branch contains the contents of `web/`, including public deployment and demo JSON.

## Verification

- `forge test` covers successful payment, per-payment rejection, cumulative daily rejection, exact-expiry rejection, revoked-session rejection, unauthorized agent, owner withdrawal, factory creation, owner-only session creation, and insufficient wallet funds.
- `demo/last-run.json` records two successful payments, three expected on-chain failures, revocation and balance reconciliation.
- `npm audit` is run during delivery. The compatible `ws` dependency override pins the patched v8 range used by ethers.

## Production roadmap

Integrate ERC-4337 smart accounts and sponsored gas, add multiple approved tokens with explicit decimal handling, introduce merchant allowlists and owner-wide spending budgets, provide a merchant SDK and agent tooling, then complete security audits and production monitoring before mainnet deployment.

## Stack

Solidity 0.8.24 · Foundry · forge-std · QDay Aevum Testnet · standard ERC-20 tUSD8 · Node.js 22 · ethers v6 · single-file HTML/CSS/JavaScript · Docker Node 22 Alpine · GitHub Pages · MIT license.

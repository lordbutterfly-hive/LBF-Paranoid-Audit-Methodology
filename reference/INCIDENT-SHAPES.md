# INCIDENT SHAPES (V2 reference)

Catalog children `INC.<id>` = one table row each (ids with commas become dashes: `7, 11, 43` = `INC.7-11-43`).
Results are never kept here, so council Stage 1 stays blind; a run's earlier results are prior art for C01 / C08.

Fifty real 2025-2026 incidents, each turned into a bug shape: a question, where such a function lives in a bridge / L2 node (an example: look for the same function in yours), how to check, and when it is done.

## Rules for the run

- Live systems: read-only probes only, one call each, no loops on public APIs. No broadcasts without the owner's go.
- Every verdict needs evidence: file:line, plus test or command output.
  - CLEAN means the check actually ran; a read alone is "READ-ONLY, not run".
  - A FINDING goes into the run's one bug file (severity per the rating system).
- Gate before any finding is recorded:
  - the four challenge questions;
  - worst-if-forged;
  - for fund loss: never downgraded as "intended / owner-trusted / latent";
  - consequence gate on every proposed fix.
- Check free disk before any devnet.
- Never print the argv of key-bearing processes.

## Four shapes without a table row below

| # | Shape |
|---|---|
| 8 | THORChain: stale TSS library leaks the vault key |
| 6 | Coldcard: weak entropy switched on by config |
| 4a | Kelp, EVM side: one verifier reading poisoned data |
| 3a | Liquid, BTC side: unbacked balance drains the reserve |

## The 50 shapes, by the question they answer

### F1. Can a signer approve what they do not see?

| # | From | Shape | Where it existed (example) | How to check | Done when |
|---|---|---|---|---|---|
| 23 | Bybit | A signer approves bytes built by software they did not verify | multisig / DAO signing kits (offline render -> sign page -> wallet); app signing flows (browser wallets, delegated auth, EVM wallets for DIDs); threshold signers signing the sighash a contract emits | Per flow: displayed vs signed bytes; is there a second independent decode (e.g. recompute the wasm CID from a reproducible build) before the signature? For TSS: is the sighash derived only from chain state every node agrees on? | Table: flow, displayed, signed, independent check yes/no |
| 5 | Drift | A signature collected now can be used much later | L1 txs (protocol expiry); L2 txs signed by external-chain keys (nonce, any expiry?); intents and allowances; DEX intents; BIP-322 signatures | Read the L2 tx and intent structs for expiry; on devnet: sign, hold N blocks or a day, then submit | Every signed object has an expiry or is listed as a finding |
| 44 | UXLINK | One authority can replace the authority set in one step | L1 authority updates on the DAO, gateway and contract-owner accounts (any timelock?); contract owner-transfer functions; EVM relayer setters; gateway key rotation | List every authority-changing op and its delay | List with delays; any zero-delay change of a fund authority = finding |
| 28 | Zoth | Admin key replaces logic | All contracts: update timelock (or upgrades by threshold signing, THORChain style) | Check that every logic replacement raises an alert before it executes | Alert path recorded |
| 2 | Bitget | Something other than agreed chain state creates a signing request the committee honours | the threshold-signing sign intake, its P2P topic, gateway actions, the node API | Trace every path into a TSS sign; on devnet, inject a forged request via p2p and via a modified node | Every path ends in consensus state, or a finding |

### F2. Can data be corrupted and lead to theft?

| # | From | Shape | Where it existed (example) | How to check | Done when |
|---|---|---|---|---|---|
| 4b | Kelp | A lying L1 API provider feeds a fake transfer or operation that a node acts on; DoS of the second provider forces single-provider mode | the L1 block streamer and block assembly, stored L1 blocks, the multi-provider check, the L1 client library; which L1 API providers the validators use (concentration) | Code: does the node verify L1 block signatures or irreversibility, or trust the JSON? Devnet: lying-API proxy on 1 node, then on all nodes; does a fake gateway deposit get credited? What does consensus do when only some nodes are lied to? | Verdict per case: 1 poisoned node, all poisoned, second provider DoSed |
| 26 | Flow | A contract duplicates or forges an asset through host calls (type confusion, ledger re-entry, intent reuse, nested-call views) | contract host functions (transfer, draw / pull, ledger, contract calls, intents) and the contract session | List every host function; adversarial wasm (a hostile-contract harness) tries each combination; property: Sigma balances conserved per asset | All host ops covered by a conservation test |
| 10 | Resolv | A value-creating action gated only by a key (no proof) and uncapped | Every function that raises a balance or supply: token / NFT templates (mint), marketplace contracts, DEX LP mint, gateway credits, bridge admin paths (abandon, dust write-off, fee reserve, recovery) | grep + read each; classify proof-gated vs key-gated, capped vs uncapped | Table of value-creating functions |
| 32 | SwissBorg | A payout's amount, fee or recipient comes from unproven third-party data | BTC fee rate in the UTXO bridge contract (who sets it, bounds?), oracle prices (oracle module, its P2P topic, the feed publisher), anything a bot supplies | Trace each input of a signed payout to a proof or a bound; try an absurd fee rate on devnet | Every input proven or bounded |
| 3b | Liquid | EVM side of the unbacked-balance drain | EVM bridge contract supply accounting | Same check as BTC (supply up only on proven deposit, down on every withdrawal) | Verdict + fix item |
| 46 | AWS DNS race | An older plan lands after a newer one and wins | Vault rotation plans vs epoch change; two bots submitting conflicting actions; leader vs fallback publishers; TSS commitments for old sessions | List multi-writer actions; for each, can a stale one land after the fresh one and override it? | List with verdicts |
| 49 | Polymarket/UMA | A price or outcome decided by whoever has the most weight | Oracle feeds (publisher, oracle topic): who publishes, how aggregated, what consumes them (fee price, stablecoin rates, DEX?) | Code + devnet with 1/3 lying publishers | Consumer list + worst case |
| 20 | Coinbase outage | A dependency fails silently (stale or empty answer, no error) and the node acts on it | DB reads (a halt on error, but a silent stale read?), L1 API stale head, bots' RPCs | Fault injection: stale/empty responses on devnet | Behaviour per dependency |
| 13 | Saga | A flaw inherited from upstream code the project forked or pinned | L1 client fork, ZK light-client fork (of sp1-helios), tss-lib, go-ethereum, WasmEdge, TinyGo, libp2p | Per fork/pin: upstream security commits and advisories since the pinned point | Table: dependency, pinned point, missing fixes |
| 25 | Cetus | A math helper's overflow check is wrong | Contracts' safeAdd64 / safeSubtract64 / mulDiv / big-int helpers, DEX math | Fuzz each helper at the edges (max, min, sign, zero) | Fuzz results |
| 51 | Trusted sender carried to the next op | A correct authority check trusts a value an outsider can produce: the engine sets a system sender for one op type and keeps it for the next item; or a payload field, an unsigned message field, a weaker key, unverified outside data or an empty config value feeds what the check trusts | L1 op loops in the state engine, L2 op decode, contract-to-contract calls, gateway and system accounts, P2P message fields, relayer- and owner-gated contract functions | For each authority check, list every line that produces the value it trusts (model/idsrc.tsv); batch test: a privileged item followed by an unprivileged one in one transaction, block or call | Every source line has a row; every risky source has a run |
| 52 | Client paying where one outside answer says | A client pays where one outside answer says: one node's dry run, one indexer, one RPC; a check between two fields of that same answer proves nothing; the node itself chosen by what it reports about itself | Web apps, SDKs, bots, relayers: deposit addresses and contracts, router and pool IDs, min-out and fee inputs, node selection | Every rank-4/5 sink names where its value goes (model/idsrc.tsv sink rows); run: one stub node returns an attacker value, the client must refuse | Every rank-4/5 sink has a row; every EXTERNAL destination has a run |

### F3. Can nodes be taken over or stopped from outside?

| # | From | Shape | Where it existed (example) | How to check | Done when |
|---|---|---|---|---|---|
| 47 | Google Cloud | One input with blank, missing or huge fields crashes every node at once | System ops (consensus version votes, elections, contract create / update, signing commitments, gateway), P2P messages (oracle, signing, blocks, DA), API inputs | Fuzz each decoder on devnet with blank/missing/oversized fields; find panics without recover on consensus paths | Decoder list, panics found or none |
| 45 | Cloudflare | Data that grows passes a fixed limit and the node fails | L1 op size limit (election bodies, signing commitments as the committee grows), block size, gossip max size, BLS bitsets, contract output size, headers per tx | Table: limit, current size on mainnet, growth per member or per day, behaviour at the limit | Table + headroom |
| 48 | Prysm | Old-but-valid messages force expensive recomputation on every node | Old blocks, old elections, old TSS rounds, old headers via p2p | Devnet: replay old messages, measure CPU | Measured |
| 1 | Binance | Something on a node is reachable that should not be | profiling listener (bind address default?), node API on validators (ops guard), DB, Docker socket, SSH; deployment defaults | Read defaults; probe the project's own nodes only; other operators' hosts only with the owner's go | Defaults table |
| 9 | AFX | Many witness keys behind one provider or account (one compromise = many keys) | Validator peers (public P2P addresses) | Group witness IPs by provider/ASN; compare with the signing threshold | Concentration table |
| 42 | BigONE | Code on witness nodes changes without review | auto-pull of mutable image tags, registry push rights, image vs git commit | Who can push; is a digest pinned; does git_commit match the image? | Path list |
| 22 | MS365 | Compound failure: some witnesses down plus a load spike | Committee liveness margin, TSS threshold | How many can be offline before blocks or TSS stop; today's participation | Margin numbers |
| 21 | Chase release | A bad release cannot be rolled back after the floor rises | Consensus floor (one-way) | Write the recovery path for a bad consensus version after activation | Runbook exists |
| 30 | Shibarium | Borrowed or short-term stake reaches 1/3 (halt) or 2/3 (sign) | Election stake: what it is, lock time, delegation | Code + cost at mainnet prices | Cost table |
| 15 | BonkDAO | A low-turnout vote passes something | What the chain decides by stake vote (consensus readiness, elections) | List votes and their quorum | List |

### F4. Who holds the keys, and what can each one do? (needs the owner for part of it)

| # | From | Shape | Where it existed (example) | How to check | Done when |
|---|---|---|---|---|---|
| 27 | Infini | Someone who left still holds an authority | L1 authorities and recovery accounts of the DAO, gateway, contract, prover and operator accounts; GitHub org admins; image registries; domain registrar; app hosting | One read-only account query for all project accounts; `gh api` org members/admins; the owner fills the rest | Authority table |
| 7, 11, 43 | Humanity, Step, WOO X | Several keys of one quorum on one person or device; keys on everyday laptops | Same accounts | Owner questionnaire: holder, device, backup location | Table |
| 39, 40 | Coinbase insider, C&M/PIX | A person with access sells it, or a contractor reaches a money path | Who has access to witness servers, bot hosts, signing kits | Owner questionnaire | Table |
| 31, 14 | Garden, IoTeX | A bot or bridge key leaks: what can it do? | BTC bot, EVM bot (registered relayer), feed publisher, proof requester | Per key: the exact functions it unlocks (a relayer key: F5.6) | Per-key power list |
| 41 | CoinDCX | Operational hot wallets hold too much | gateway float, proof-requester account, operator account, bot gas wallets, BTC fee reserve | Read balances; who can move them | Table |
| 12, 38 | Arkea, Salesloft | A third party (provider, SaaS, OAuth app) can reach a money path or a release | RPC providers, prover-network account, hosting providers, GitHub apps on the org, hosting tokens | List integrations and their scopes | Table |
| 29 | ZKsync airdrop | Old or unused contracts still hold funds or admin powers | Every deployed contract | Per contract: owner, balance, owner-only functions still callable | Table |
| 19, 37, 35 | Jscrambler, Nx, Shai-Hulud | Dev machines leak secrets (AI tool configs, tokens, keys) | Developer machines (API keys, service tokens, signing keys passing through shared memory, package installs) | List secrets at rest; npm global and postinstall exposure | List + clean-up items |

### F5. Release path and supply chain

| # | From | Shape | Where it existed (example) | How to check | Done when |
|---|---|---|---|---|---|
| 33 | Trust Wallet | A publish credential pushes code to users or nodes with no review | image registry push + auto-pull; app hosting deploy; npm publish of SDKs | Who holds each credential; is there a review gate after publish? | Table |
| 17, 36 | IronWorm/Megalodon, tj-actions | CI workflows leak secrets or run untrusted code | CI workflows in every repo: actions pinned by SHA?, `pull_request_target`? | Re-check on GitHub (`gh api`, the clones may be stale): triggers, `permissions:`, secrets used, SHA pins, OIDC | Per-workflow verdict |
| 34, 16, 18 | chalk/debug, dYdX packages, TrapDoor | Build pulls a fresh malicious version; or what is published differs from the source | package.json in every app, SDK, indexer, relay and bot; Dockerfiles in node, indexer and deployment repos | Lockfile present and used (`npm ci`)? Caret ranges? Install scripts? Published npm/image == source? | Table |
| 50 | CPIMP | A stranger calls init between deploy and the owner's init | every contract init export; EVM deposit contracts | Per init: who may call it, and is deploy+init atomic? | Table |
| 24 | Upbit | The project's own signatures leak the key (repeated or related nonces) | All vault signatures on BTC and Ethereum (all generations) | Collect every signature; check repeated r and simple relations | Scan output |
| F5.6 | Relayer key (Garden shape) | What a stolen registered-relayer key does | EVM bridge contract: every relayer-gated site | Per relayer-gated site: what the key unlocks | Power list |

## Tools that fit these shapes
- a local devnet (full gate set);
- a lying RPC proxy for the L1 / Ethereum API;
- a hostile-contract harness (adversarial wasm);
- read-only API queries on a release node;
- `gh api` for org/workflow facts.


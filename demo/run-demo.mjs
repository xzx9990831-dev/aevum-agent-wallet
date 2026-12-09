import { ethers } from 'ethers';
import fs from 'node:fs';
import os from 'node:os';
import assert from 'node:assert/strict';
const d = JSON.parse(fs.readFileSync('deployments.json'));
const provider = new ethers.JsonRpcProvider(process.env.RPC || d.rpc, d.chainId, { staticNetwork: true });
provider.pollingInterval = 1000;
const home = os.homedir();
const ownerKey = process.env.OWNER_PRIVATE_KEY || JSON.parse(fs.readFileSync(`${home}/aevum-test-wallet.json`)).private_key;
const agentKey = process.env.AGENT_PRIVATE_KEY || fs.readFileSync(`${home}/aevum-agent-wallet.txt`, 'utf8').trim().split(/\s+/)[1];
const owner = new ethers.Wallet(ownerKey, provider);
const agent = new ethers.Wallet(agentKey, provider);
assert.equal(owner.address.toLowerCase(), d.owner.toLowerCase());
assert.equal(agent.address.toLowerCase(), d.agent.toLowerCase());
const merchantFile = `${home}/aevum-merchant-wallet.txt`;
if (!fs.existsSync(merchantFile)) {
  const merchant = ethers.Wallet.createRandom();
  fs.writeFileSync(merchantFile, `${merchant.address}\t${merchant.privateKey}\n`, { mode: 0o600 });
}
const merchant = fs.readFileSync(merchantFile, 'utf8').trim().split(/\s+/)[0];
assert.notEqual(merchant.toLowerCase(), agent.address.toLowerCase());
const abi = JSON.parse(fs.readFileSync('out/AgentWallet.sol/AgentWallet.json')).abi;
const wallet = new ethers.Contract(d.wallet, abi, agent);
const token = new ethers.Contract(d.token, ['function balanceOf(address) view returns(uint256)'], provider);
const options = { type: 0, gasPrice: (await provider.getFeeData()).gasPrice };
const result = { startedAt: new Date().toISOString(), chainId: d.chainId, wallet: d.wallet, sessionId: d.sessionId, owner: owner.address, agent: agent.address, merchant, steps: [], passed: false };
const save = () => fs.writeFileSync('demo/last-run.json', JSON.stringify(result, null, 2) + '\n');
async function balances() {
  const rows = {};
  for (const [name, address] of Object.entries({ owner: owner.address, agent: agent.address, merchant, wallet: d.wallet })) {
    rows[name] = { address, tUSD8: ethers.formatUnits(await token.balanceOf(address), 6), tQDAY: ethers.formatEther(await provider.getBalance(address)) };
  }
  return rows;
}
async function send(label, promise) {
  const tx = await promise;
  const receipt = await tx.wait();
  const step = { label, status: 'success', txHash: receipt.hash, blockNumber: receipt.blockNumber, explorer: `${d.explorer}/tx/${receipt.hash}` };
  result.steps.push(step); save(); console.log(label, step.txHash, step.explorer);
  return receipt;
}
async function rejected(label, amount, expected) {
  let reason;
  try { await wallet.pay.staticCall(d.sessionId, merchant, amount); } catch (error) {
    const data = error.data || error.info?.error?.data;
    try { reason = wallet.interface.parseError(data)?.name; } catch {}
    reason ||= error.revert?.name || error.shortMessage || '';
  }
  assert.ok(reason?.includes(expected), `Expected ${expected}, got ${reason}`);
  // Send the same invalid call to retain a real reverted transaction as audit evidence.
  const tx = await wallet.pay(d.sessionId, merchant, amount, { ...options, gasLimit: 150000 });
  let receipt;
  try { receipt = await tx.wait(); } catch (error) { receipt = error.receipt; }
  assert.equal(receipt?.status, 0, 'Invalid payment must revert on chain');
  const step = { label, status: 'expected-revert', reason, txHash: receipt.hash, blockNumber: receipt.blockNumber, explorer: `${d.explorer}/tx/${receipt.hash}` };
  result.steps.push(step); save(); console.log(label, reason, step.txHash, step.explorer);
}
try {
  const session = await wallet.getSession(d.sessionId);
  assert.ok(session.active && session.spentToday === 0n, 'Demo needs an active, unspent session. Create a fresh session and update deployments.json before rerunning.');
  result.initialBalances = await balances();
  console.table(result.initialBalances);
  if (await provider.getBalance(agent.address) < ethers.parseEther('0.002')) {
    await send('Fund agent transaction gas', owner.sendTransaction({ ...options, to: agent.address, value: ethers.parseEther('0.003') }));
  }
  await send('Payment 1: 1.5 tUSD8', wallet.pay(d.sessionId, merchant, 1500000n, options));
  await rejected('Reject 2.5 tUSD8 per-transaction limit', 2500000n, 'PerTxLimitExceeded');
  await send('Payment 2: 1.5 tUSD8', wallet.pay(d.sessionId, merchant, 1500000n, options));
  await rejected('Reject 0.1 tUSD8 daily limit', 100000n, 'DailyLimitExceeded');
  await send('Owner revokes session', wallet.connect(owner).revokeSession(d.sessionId, options));
  await rejected('Reject 0.1 tUSD8 revoked session', 100000n, 'SessionInactive');
  result.finalBalances = await balances();
  assert.equal(Number(result.finalBalances.merchant.tUSD8) - Number(result.initialBalances.merchant.tUSD8), 3);
  assert.equal(Number(result.initialBalances.wallet.tUSD8) - Number(result.finalBalances.wallet.tUSD8), 3);
  assert.equal((await wallet.getSession(d.sessionId)).active, false);
  assert.equal((await wallet.getSession(d.sessionId)).spentToday, 3000000n);
  result.passed = true; result.finishedAt = new Date().toISOString(); save();
  console.table(result.finalBalances);
  console.log('DEMO PASSED');
} catch (error) {
  result.error = error.shortMessage || error.message; save();
  console.error(result.error); process.exitCode = 1;
}

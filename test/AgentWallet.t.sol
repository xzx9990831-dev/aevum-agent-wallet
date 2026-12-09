// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {AgentWallet} from "../src/AgentWallet.sol";
import {AgentWalletFactory} from "../src/AgentWalletFactory.sol";

contract MockToken {
    mapping(address => uint256) public balanceOf;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "ERC20: transfer amount exceeds balance");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }
}

contract AgentWalletTest is Test {
    MockToken token;
    AgentWallet wallet;
    AgentWalletFactory factory;
    address owner = address(0xA11CE);
    address agent = address(0xB0B);
    address merchant = address(0xCAFE);
    uint256 sessionId;
    uint256 constant UNIT = 1e6;

    function setUp() public {
        token = new MockToken();
        wallet = new AgentWallet(owner, address(token));
        factory = new AgentWalletFactory(address(token));
        token.mint(address(wallet), 10 * UNIT);
        vm.prank(owner);
        sessionId = wallet.createSession(agent, 2 * UNIT, 3 * UNIT, block.timestamp + 30 days);
    }

    function testAgentCanPayWithinLimits() public {
        vm.prank(agent);
        wallet.pay(sessionId, merchant, 15e5);
        assertEq(token.balanceOf(merchant), 15e5);
    }

    function testRejectsPaymentAbovePerTransactionLimit() public {
        vm.prank(agent);
        vm.expectRevert(AgentWallet.PerTxLimitExceeded.selector);
        wallet.pay(sessionId, merchant, 25e5);
    }

    function testRejectsCumulativeDailyLimit() public {
        vm.startPrank(agent);
        wallet.pay(sessionId, merchant, 2 * UNIT);
        vm.expectRevert(AgentWallet.DailyLimitExceeded.selector);
        wallet.pay(sessionId, merchant, 2 * UNIT);
        vm.stopPrank();
    }

    function testRejectsExpiredSession() public {
        vm.warp(block.timestamp + 30 days);
        vm.prank(agent);
        vm.expectRevert(AgentWallet.SessionExpired.selector);
        wallet.pay(sessionId, merchant, UNIT);
    }

    function testRejectsRevokedSession() public {
        vm.prank(owner);
        wallet.revokeSession(sessionId);
        vm.prank(agent);
        vm.expectRevert(AgentWallet.SessionInactive.selector);
        wallet.pay(sessionId, merchant, UNIT);
    }

    function testRejectsNonAgent() public {
        vm.prank(address(0xBAD));
        vm.expectRevert(AgentWallet.UnauthorizedAgent.selector);
        wallet.pay(sessionId, merchant, UNIT);
    }

    function testOwnerCanWithdraw() public {
        vm.prank(owner);
        wallet.withdraw(4 * UNIT);
        assertEq(token.balanceOf(owner), 4 * UNIT);
    }

    function testFactoryCreatesAndRecordsWallet() public {
        vm.prank(owner);
        address created = factory.createWallet();
        assertEq(factory.walletOf(owner), created);
        assertEq(AgentWallet(created).owner(), owner);
    }

    function testOnlyOwnerCanCreateSessionAndRevoke() public {
        vm.prank(agent);
        vm.expectRevert(AgentWallet.UnauthorizedOwner.selector);
        wallet.createSession(agent, UNIT, UNIT, block.timestamp + 1 days);
    }

    function testCannotPayMoreThanWalletBalance() public {
        vm.prank(owner);
        uint256 smallSession = wallet.createSession(agent, 20 * UNIT, 20 * UNIT, block.timestamp + 1 days);
        vm.prank(agent);
        vm.expectRevert(AgentWallet.InsufficientBalance.selector);
        wallet.pay(smallSession, merchant, 20 * UNIT);
    }
}

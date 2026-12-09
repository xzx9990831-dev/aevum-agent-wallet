// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AgentWallet} from "./AgentWallet.sol";

contract AgentWalletFactory {
    address public immutable token;
    mapping(address => address) public walletOf;
    event WalletCreated(address indexed owner, address indexed wallet);

    constructor(address token_) {
        require(token_ != address(0), "invalid token");
        token = token_;
    }

    function createWallet() external returns (address wallet) {
        wallet = address(new AgentWallet(msg.sender, token));
        walletOf[msg.sender] = wallet;
        emit WalletCreated(msg.sender, wallet);
    }
}

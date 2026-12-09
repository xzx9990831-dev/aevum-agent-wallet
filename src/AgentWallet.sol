// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20AgentWallet {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
}

contract AgentWallet {
    error UnauthorizedOwner();
    error UnauthorizedAgent();
    error SessionNotFound();
    error SessionInactive();
    error SessionExpired();
    error PerTxLimitExceeded();
    error DailyLimitExceeded();
    error TokenTransferFailed();
    error InsufficientBalance();
    error InvalidAddress();
    error InvalidLimits();

    struct Session {
        address agent;
        uint256 perTxLimit;
        uint256 dailyLimit;
        uint256 expiry;
        bool active;
    }

    address public immutable owner;
    IERC20AgentWallet public immutable token;
    uint256 public nextSessionId = 1;
    mapping(uint256 => Session) private sessions;
    mapping(uint256 => mapping(uint256 => uint256)) private spentByDay;

    event SessionCreated(
        uint256 indexed sessionId, address indexed agent, uint256 perTxLimit, uint256 dailyLimit, uint256 expiry
    );
    event SessionRevoked(uint256 indexed sessionId);
    event Payment(
        uint256 indexed sessionId, address indexed agent, address indexed merchant, uint256 amount, uint256 timestamp
    );
    event Withdrawal(address indexed owner, uint256 amount);

    modifier onlyOwner() {
        if (msg.sender != owner) revert UnauthorizedOwner();
        _;
    }

    constructor(address owner_, address token_) {
        if (owner_ == address(0) || token_ == address(0)) revert InvalidAddress();
        owner = owner_;
        token = IERC20AgentWallet(token_);
    }

    function createSession(address agent, uint256 perTxLimit, uint256 dailyLimit, uint256 expiry)
        external
        onlyOwner
        returns (uint256 sessionId)
    {
        if (agent == address(0)) revert InvalidAddress();
        if (perTxLimit == 0 || dailyLimit < perTxLimit || expiry <= block.timestamp) revert InvalidLimits();
        sessionId = nextSessionId++;
        sessions[sessionId] = Session(agent, perTxLimit, dailyLimit, expiry, true);
        emit SessionCreated(sessionId, agent, perTxLimit, dailyLimit, expiry);
    }

    function pay(uint256 sessionId, address merchant, uint256 amount) external {
        Session storage session = sessions[sessionId];
        if (session.agent == address(0)) revert SessionNotFound();
        if (msg.sender != session.agent) revert UnauthorizedAgent();
        if (!session.active) revert SessionInactive();
        if (block.timestamp >= session.expiry) revert SessionExpired();
        if (amount == 0 || amount > session.perTxLimit) revert PerTxLimitExceeded();
        uint256 day = block.timestamp / 1 days;
        if (spentByDay[sessionId][day] + amount > session.dailyLimit) revert DailyLimitExceeded();
        spentByDay[sessionId][day] += amount;
        if (token.balanceOf(address(this)) < amount) revert InsufficientBalance();
        if (!token.transfer(merchant, amount)) revert TokenTransferFailed();
        emit Payment(sessionId, msg.sender, merchant, amount, block.timestamp);
    }

    function revokeSession(uint256 sessionId) external onlyOwner {
        if (sessions[sessionId].agent == address(0)) revert SessionNotFound();
        sessions[sessionId].active = false;
        emit SessionRevoked(sessionId);
    }

    function withdraw(uint256 amount) external onlyOwner {
        if (!token.transfer(owner, amount)) revert TokenTransferFailed();
        emit Withdrawal(owner, amount);
    }

    function getSession(uint256 sessionId)
        external
        view
        returns (address agent, uint256 perTxLimit, uint256 dailyLimit, uint256 expiry, bool active, uint256 spentToday)
    {
        Session storage session = sessions[sessionId];
        return (
            session.agent,
            session.perTxLimit,
            session.dailyLimit,
            session.expiry,
            session.active,
            spentByDay[sessionId][block.timestamp / 1 days]
        );
    }
}

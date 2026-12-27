// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {FHE, ebool, euint64, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaMultiChainConfig} from "@fhevm/solidity/config/ZamaConfig.sol";
import {IERC7984} from "../../src/interfaces/IERC7984.sol";

/// @title MockConfidentialUSDC — Local Foundry test mock matching ERC-7984 silent-zero transfer semantics
contract MockConfidentialUSDC is ZamaMultiChainConfig, IERC7984 {
    mapping(address => euint64) private _balances;
    mapping(address => mapping(address => uint48)) private _operators;

    error UnauthorizedOperator();

    function name() external pure returns (string memory) {
        return "Confidential USDC (Mock)";
    }

    function symbol() external pure returns (string memory) {
        return "cUSDC";
    }

    function decimals() external pure returns (uint8) {
        return 6;
    }

    function confidentialBalanceOf(address account) external view returns (euint64) {
        return _balances[account];
    }

    function isOperator(address holder, address spender) public view returns (bool) {
        return holder == spender || _operators[holder][spender] >= uint48(block.timestamp);
    }

    function setOperator(address operator, uint48 until) external {
        _operators[msg.sender][operator] = until;
    }

    function mint(address to, uint64 clearAmount) external {
        euint64 amt = FHE.asEuint64(clearAmount);
        euint64 current = _balances[to];
        euint64 updated = FHE.isInitialized(current) ? FHE.add(current, amt) : amt;
        _balances[to] = updated;
        FHE.allowThis(updated);
        FHE.allow(updated, to);
    }

    function confidentialTransfer(address to, euint64 amount) external returns (euint64 transferred) {
        return _transfer(msg.sender, to, amount);
    }

    function confidentialTransferFrom(address from, address to, euint64 amount) external returns (euint64 transferred) {
        if (!isOperator(from, msg.sender)) revert UnauthorizedOperator();
        return _transfer(from, to, amount);
    }

    function confidentialTransferFrom(
        address from,
        address to,
        externalEuint64 encryptedAmount,
        bytes calldata inputProof
    ) external returns (euint64 transferred) {
        if (!isOperator(from, msg.sender)) revert UnauthorizedOperator();
        euint64 amount = FHE.fromExternal(encryptedAmount, inputProof);
        return _transfer(from, to, amount);
    }

    function _transfer(address from, address to, euint64 amount) internal returns (euint64 transferred) {
        euint64 fromBal = FHE.isInitialized(_balances[from]) ? _balances[from] : FHE.asEuint64(0);
        ebool hasEnough = FHE.ge(fromBal, amount);
        transferred = FHE.select(hasEnough, amount, FHE.asEuint64(0));

        euint64 newFrom = FHE.sub(fromBal, transferred);
        _balances[from] = newFrom;
        FHE.allowThis(newFrom);
        FHE.allow(newFrom, from);

        euint64 toBal = FHE.isInitialized(_balances[to]) ? _balances[to] : FHE.asEuint64(0);
        euint64 newTo = FHE.add(toBal, transferred);
        _balances[to] = newTo;
        FHE.allowThis(newTo);
        FHE.allow(newTo, to);

        FHE.allowThis(transferred);
        FHE.allow(transferred, msg.sender);
        FHE.allow(transferred, to);
    }
}

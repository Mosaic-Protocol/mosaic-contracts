// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {RiskEngine} from "@vm/RiskEngine.sol";
import {VM_IVenueAdapter} from "@vm/interfaces/VM_IVenueAdapter.sol";
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

/// @notice Minimal venue counterparty for OneBookVault e2e coverage: pays the vault on winnings,
///         pulls from it on losses. Mirrors the MockAdapter used in the unit test.
contract VM_OneBookVaultAdapterMock is VM_IVenueAdapter {
    IERC20 public usdc;
    uint public calls;
    uint public lastOutcome;
    RiskEngine.Side public lastSide;
    uint public lastSize;

    constructor(IERC20 usdc_) {
        usdc = usdc_;
    }

    function acquire(
        uint outcomeId,
        RiskEngine.Side side,
        uint size,
        uint
    ) external returns (uint) {
        calls++;
        lastOutcome = outcomeId;
        lastSide = side;
        lastSize = size;
        return size;
    }

    function settle(int netPnl) external {
        if (netPnl > 0) {
            usdc.transfer(msg.sender, uint(netPnl));
        } else if (netPnl < 0) {
            usdc.transferFrom(msg.sender, address(this), uint(-netPnl));
        }
    }
}

// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {RiskEngine} from "@vm/RiskEngine.sol";

/// @notice The "buy in both markets" seam. The vault calls this to acquire outcome tokens from an
///         external venue (Polymarket CTF, Spend, ...) on the user's behalf. Mocked in tests.
interface VM_IVenueAdapter {
    function acquire(
        uint outcomeId,
        RiskEngine.Side side,
        uint size,
        uint price
    ) external returns (uint filled);

    /// @notice Settle a resolved leg's net PnL in USDC with the calling vault. Positive => the venue
    ///         pays the vault (winnings); negative => the vault pays the venue (loss). Real adapters
    ///         redeem/settle the underlying outcome tokens; the sign convention is the vault's.
    function settle(int netPnl) external;
}

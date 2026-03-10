// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

interface PR_IRewarder {
    //--------------------------------------------------------------------------
    // Functions

    /// @notice Distributes part of the contract balance as rewards to a receiver based on the multiplier and divisor.
    /// @dev    Only callable by the authorized reward caller. Distributes rewards proportionally
    ///         based on the multiplier and divisor.
    /// @param   receiver_ The address of the receiver to receive rewards.
    /// @param   multiplier_ The multiplier to apply to the balance of each asset.
    /// @param   divisor_ The divisor to apply to the balance of each asset.
    function reward(address receiver_, uint multiplier_, uint divisor_) external;
}

// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import {
    VM_IQuadraticLaunchpad
} from "@vm/interfaces/VM_IQuadraticLaunchpad.sol";

/**
 * @title   Mosaic Launchpad Bancor Bonding Curve Funding Manager Interface (RequireFactory)
 *
 * @notice  Interface for the Launchpad Bancor Bonding Curve Funding Manager module
 *          that extends the base bonding curve functionality with Pool
 *          integration for liquidity provision and requires factory confirmation.
 *
 * @dev     This interface defines the contract for managing bonding curves
 *          with Bancor formula and automatic Pool pool creation when
 *          threshold is reached. Requires factory confirmation before use.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
interface VM_IQuadraticLaunchpadRequiresFactory is VM_IQuadraticLaunchpad {
    //--------------------------------------------------------------------------
    // Errors

    /// @notice Staking confirmation is required before using the bonding curve.
    error FM_BC_Bancor_Launchpad__NotEnabled();

    //--------------------------------------------------------------------------
    // Events

    /// @notice Emitted when Launchpad factory confirmation is set.
    /// @param  factory The address of the factory that confirmed.
    event LaunchpadFactoryConfirmed(address indexed factory);

    //--------------------------------------------------------------------------
    // Public Functions

    /// @notice Confirms the caller as the Launchpad BC Factory.
    function confirmAsLaunchpadFactory() external;
}

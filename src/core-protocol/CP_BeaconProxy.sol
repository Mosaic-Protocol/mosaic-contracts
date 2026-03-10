// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";

// External Dependencies
import {Proxy} from "@oz/proxy/Proxy.sol";

/**
 * @title   Mosaic Beacon Proxy
 *
 * @notice  Acts as a proxy for Mosaic's smart contracts, allowing for upgrades
 *          to contract implementations without affecting the existing state or contract
 *          addresses, thereby achieving upgradeable contracts.
 *
 * @dev     Implements the Proxy pattern by referencing the {CP_Beacon}, which holds
 *          the address of the current implementation to which calls are delegated.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract CP_BeaconProxy is Proxy {
    //--------------------------------------------------------------------------
    // Events

    /// @notice Proxy upgraded to new {CP_Beacon} instance.
    /// @param  beacon The new {CP_Beacon} instance.
    event BeaconUpgraded(CP_IBeacon indexed beacon);

    //--------------------------------------------------------------------------
    // State

    /// @notice {CP_Beacon} instance that points to the implementation.
    CP_IBeacon private immutable _beacon;

    //--------------------------------------------------------------------------
    // Constructor

    /// @notice Constructs the {CP_BeaconProxy}.
    /// @dev	Sets the {CP_Beacon} instance that contains the implementation address.
    /// @param  beacon The {CP_Beacon} instance.
    constructor(CP_IBeacon beacon) {
        _beacon = beacon;
        emit BeaconUpgraded(beacon);
    }

    //--------------------------------------------------------------------------
    // Public Functions

    /// @dev	This overrides the possible use of a "version" function in the modules that are
    ///         called via the Proxy Beacon structure.
    /// @notice Returns the version of the linked implementation.
    /// @return Major version.
    /// @return Minor version.
    /// @return Patch version.
    function version() external view returns (uint, uint, uint) {
        return _beacon.version();
    }

    /// @dev    Fallback function to delegate calls to the implementation contract
    ///         even if the call data is empty but msg.value > 0.
    receive() external payable virtual {
        _fallback();
    }

    //--------------------------------------------------------------------------
    // Internal View Functions

    /// @inheritdoc Proxy
    function _implementation() internal view override returns (address) {
        return _beacon.implementation();
    }
}

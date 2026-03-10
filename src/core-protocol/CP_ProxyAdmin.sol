// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {CP_IProxyAdmin} from "@cp/interfaces/CP_IProxyAdmin.sol";
import {
    CP_ITransparentUpgradeableProxy
} from "@cp/interfaces/CP_ITransparentUpgradeableProxy.sol";

// External Dependencies
import {Ownable} from "@oz/access/Ownable.sol";
import {Ownable2Step} from "@oz/access/Ownable2Step.sol";

/**
 * @title   Mosaic Proxy Admin
 *
 * @notice  Acts as the admin of the {CP_TransparentUpgradeableProxy}s
 *          and is responsible for upgrading the proxies to the newest version.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 * @author  Mosaic
 */
contract CP_ProxyAdmin is Ownable2Step, CP_IProxyAdmin {
    //--------------------------------------------------------------------------
    // Constructor

    /// @notice Constructs the {CP_ProxyAdmin}.
    /// @param  initialOwner The initial owner of the contract.
    constructor(address initialOwner) Ownable(initialOwner) {}

    //--------------------------------------------------------------------------
    // onlyOwner Mutating Functions

    /// @inheritdoc CP_IProxyAdmin
    function upgradeToNewestVersion(CP_ITransparentUpgradeableProxy proxy)
        external
        onlyOwner
    {
        proxy.upgradeToNewestVersion();
    }

    /// @inheritdoc CP_IProxyAdmin
    function upgradeToNewestVersionBatched(CP_ITransparentUpgradeableProxy[] calldata proxies)
        external
        onlyOwner
    {
        for (uint i; i < proxies.length; ++i) {
            proxies[i].upgradeToNewestVersion();
        }
    }
}

// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_ITransparentUpgradeableProxy
} from "./CP_ITransparentUpgradeableProxy.sol";

interface CP_IProxyAdmin {
    /// @notice Upgrades the corresponding {CP_TransparentUpgradeableProxy} to the newest version of the implementation.
    /// @dev	This contract must be othe admin/owner of the proxy.
    /// @param  proxy The proxy to upgrade.
    function upgradeToNewestVersion(CP_ITransparentUpgradeableProxy proxy)
        external;

    /// @notice Upgrades multiple {CP_TransparentUpgradeableProxy}s to the newest version of the implementation.
    /// @dev	This contract must be othe admin/owner of the proxies.
    /// @param  proxies The proxies to upgrade.
    function upgradeToNewestVersionBatched(CP_ITransparentUpgradeableProxy[] calldata proxies)
        external;
}

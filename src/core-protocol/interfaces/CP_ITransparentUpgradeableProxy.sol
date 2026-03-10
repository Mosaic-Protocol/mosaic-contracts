// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// External Interfaces
import {IERC1967} from "@oz/interfaces/IERC1967.sol";

interface CP_ITransparentUpgradeableProxy is IERC1967 {
    function upgradeToNewestVersion() external;
}

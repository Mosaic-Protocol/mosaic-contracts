// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {CP_ProtocolAdmin} from "@cp/CP_ProtocolAdmin.sol";
import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";

contract CP_ProtocolAdmin_Exposed is CP_ProtocolAdmin {
    function exposed_addBeaconToLinkedBeacons(CP_IBeacon beacon) external {
        _addBeaconToLinkedBeacons(beacon);
    }
}

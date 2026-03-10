pragma solidity ^0.8.24;

import {CP_BeaconMock} from "@mocks/core-protocol/CP_BeaconMock.sol";

import {Ownable2Step} from "@oz/access/Ownable2Step.sol";
import {Context, Ownable} from "@oz/access/Ownable.sol";

contract CP_BeaconOwnableMock is CP_BeaconMock, Ownable2Step {
    constructor(address owner) Ownable(owner) {
        // NO-OP
    }
}

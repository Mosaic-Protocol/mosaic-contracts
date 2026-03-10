// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {B_IPaymentClient} from "@base/interfaces/B_IPaymentClient.sol";
// Internal Dependencies
import {PR_SimplePaymentProcessor} from "@pr/PR_SimplePaymentProcessor.sol";

contract PR_SimplePaymentProcessor_Exposed is PR_SimplePaymentProcessor {
    function exposed_validPaymentReceiver(address addr)
        external
        view
        returns (bool)
    {
        return _validPaymentReceiver(addr);
    }

    function exposed__validTotal(uint _total) external pure returns (bool) {
        return _validTotal(_total);
    }

    function exposed_validOriginAndTargetChain(
        uint originChainId,
        uint targetChainId
    ) external view returns (bool) {
        return _validOriginAndTargetChain(originChainId, targetChainId);
    }

    function exposed_validPaymentToken(address _token) external returns (bool) {
        return _validPaymentToken(_token);
    }
}

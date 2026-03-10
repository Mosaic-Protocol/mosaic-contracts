// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {PR_BountyClient} from "@pr/PR_BountyClient.sol";

contract PR_BountyClient_Exposed is PR_BountyClient {
    //--------------------------------------------------------------------------
    // Modifier Access

    function validArrayLengthsCheck(
        uint minimumPayoutAmountLength,
        uint maximumPayoutAmountLength,
        uint detailArrayLength
    )
        external
        pure
        validArrayLengths(
            minimumPayoutAmountLength,
            maximumPayoutAmountLength,
            detailArrayLength
        )
    {}

    //--------------------------------------------------------------------------
    // Internal Functions

    function direct__validPayoutAmounts(
        uint minimumPayoutAmount,
        uint maximumPayoutAmount
    ) external pure {
        _validPayoutAmounts(minimumPayoutAmount, maximumPayoutAmount);
    }

    function direct__addBounty(
        uint minimumPayoutAmount,
        uint maximumPayoutAmount,
        bytes calldata details
    ) external returns (uint) {
        return _addBounty(minimumPayoutAmount, maximumPayoutAmount, details);
    }
}

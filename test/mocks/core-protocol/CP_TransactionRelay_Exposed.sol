// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {CP_TransactionRelay} from "@cp/CP_TransactionRelay.sol";

contract CP_TransactionRelay_Exposed is CP_TransactionRelay {
    constructor() {}

    function original_validate(ForwardRequestData calldata request)
        external
        view
        returns (
            bool isTrustedForwarder,
            bool active,
            bool signerMatch,
            address signer
        )
    {
        return _validate(request);
    }
}

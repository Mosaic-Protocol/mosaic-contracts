// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {RiskEngine} from "@vm/RiskEngine.sol";
import {Staging} from "@vm/Staging.sol";

/// @title VM_IOneBookVault — pooled USDC + internal ledger for staged prediction-market books
/// @notice Mosaic vault-management module interface (PRD §7.2, §8). Holds collateral, gates staged
///         opens on `available >= startReserve`, and settles staged books via a venue adapter.
interface VM_IOneBookVault {
    //--------------------------------------------------------------------------
    // Types

    enum Status {
        NONE,
        ACTIVE,
        COMPLETE,
        ABORTED
    }

    struct Book {
        address owner;
        uint stage; // index of the currently-live stage
        uint reserved; // collateral locked for the live stage
        Status status;
        RiskEngine.Leg[] plan;
        uint[] resolutionTimes; // §6.5/§6.7: expected settlement timestamp per stage
    }

    //--------------------------------------------------------------------------
    // Errors

    error Module__OneBookVault__InsufficientCollateral();
    error Module__OneBookVault__BookNotActive();
    error Module__OneBookVault__ResolutionTimesLengthMismatch();

    //--------------------------------------------------------------------------
    // Events

    event Deposit(address indexed from, uint amount);
    event Withdraw(address indexed to, uint amount);
    event BookOpened(uint indexed bookId, address indexed owner, uint reserved);
    event BookResolved(
        uint indexed bookId, bool won, int pnl, Staging.Action action
    );

    //--------------------------------------------------------------------------
    // Functions

    /// @notice Deposits USDC into the caller's internal ledger balance.
    function deposit(uint amount) external;

    /// @notice Withdraws USDC, but only collateral not reserved by a live book (§8.5).
    function withdraw(uint amount) external;

    /// @notice Open a staged plan: reserve the first stage's max-loss + buffer, acquire its leg,
    ///         record the book. `resolutionTimes[i]` is stage `i`'s expected settlement timestamp
    ///         (§6.5 buffer input), one per `plan` entry.
    function openStaged(
        RiskEngine.Leg[] calldata plan,
        uint[] calldata resolutionTimes
    ) external returns (uint bookId);

    /// @notice Report the live stage's outcome. Callable only by an address holding the
    ///         `RESOLVER_ROLE` (a keeper/oracle relaying the venue result).
    function resolve(uint bookId, bool won) external;

    /// @notice Collateral available to reserve = balance - already-reserved.
    function available(address user) external view returns (uint);

    function bookStage(uint bookId) external view returns (uint);

    function bookReserved(uint bookId) external view returns (uint);

    function bookStatus(uint bookId) external view returns (Status);
}

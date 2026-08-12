// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {RiskEngine} from "@vm/RiskEngine.sol";

/// @title Staging — conditional sequential books (PRD §6.7)
/// @notice A staged plan is an ordered list of single-leg stages. You open one at a time:
///         win a stage → recycle its collateral+winnings into the next; lose any stage → abort
///         the whole plan. This layer sequences risk; it never nets. The open-time margin is the
///         FIRST stage's max-loss only — later stages' collateral is not pre-credited (§6.7).
library Staging {
    uint internal constant BPS = 10_000;

    enum Action {
        OPEN_NEXT, // won a non-final stage -> stage the next one
        COMPLETE, // won the final stage -> plan done
        ABORT // lost any stage -> call the whole thing off
    }

    /// @notice Collateral to lock to START the plan = max-loss of the first stage alone.
    ///         Never includes later stages (no pre-credit of contingent winnings, §6.7).
    function startReserve(RiskEngine.Leg[] memory stages)
        internal
        pure
        returns (int)
    {
        return stageReserve(stages, 0); // first stage only — no pre-credit (§6.7)
    }

    /// @notice Max-loss of a single stage in isolation (what you reserve when that stage is live).
    function stageReserve(RiskEngine.Leg[] memory stages, uint index)
        internal
        pure
        returns (int)
    {
        require(index < stages.length, "Staging: bad stage");
        RiskEngine.Leg[] memory one = new RiskEngine.Leg[](1);
        one[0] = stages[index];
        RiskEngine.Constraint[] memory none = new RiskEngine.Constraint[](0);
        return RiskEngine.maxLoss(one, none);
    }

    /// @notice Collateral to reserve for the live stage = its max-loss + the §6.5 buffer.
    ///         `resolutionTime` is that stage's expected settlement timestamp; `nowTs` is the
    ///         current time (caller passes `block.timestamp`, kept as a param for pure testing).
    /// @dev Profit-only stage (maxLoss <= 0) needs no margin, buffer included.
    function requiredMargin(
        RiskEngine.Leg[] memory stages,
        uint index,
        uint resolutionTime,
        uint nowTs
    ) internal pure returns (uint) {
        int loss = stageReserve(stages, index);
        if (loss <= 0) return 0;
        uint base = uint(loss);
        return base
            + (base * _bufferBps(stages[index].price, resolutionTime, nowTs))
            / BPS;
    }

    /// @dev §6.5 buffer: additive bps on top of raw maxLoss, capped at 500bps (5%) by construction.
    ///      - Price-extremity: legs priced near a near-certain outcome carry more mark-staleness /
    ///        dispute risk than the raw maxLoss captures (a wrong "sure thing" is rare but real).
    ///      - Time-to-resolution: less runway to unwind a bad fill or react to a dispute the closer
    ///        the stage is to settling (also covers execution slippage while a near-term leg fills).
    function _bufferBps(uint price, uint resolutionTime, uint nowTs)
        private
        pure
        returns (uint bps)
    {
        bps = (price <= 50_000 || price >= RiskEngine.ONE - 50_000) ? 300 : 100;

        uint timeLeft = resolutionTime > nowTs ? resolutionTime - nowTs : 0;
        if (timeLeft <= 1 days) bps += 200;
        else if (timeLeft <= 7 days) bps += 100;
    }

    /// @notice Net PnL (over cost) of one resolved leg, 1e6 units. `won` = the leg paid off
    ///         (LONG: outcome YES; SHORT: outcome NO). Assumes 0 < price < ONE.
    function settle(RiskEngine.Leg memory leg, bool won)
        internal
        pure
        returns (int)
    {
        int shares = int(leg.size);
        int profitIfPaid = leg.side == RiskEngine.Side.LONG
            ? int(RiskEngine.ONE - leg.price)  // LONG: gain ONE-price per share
            : int(leg.price); // SHORT: keep the price premium per share
        int lossIfNot = leg.side == RiskEngine.Side.LONG
            ? int(leg.price)  // LONG: lose the price paid
            : int(RiskEngine.ONE - leg.price); // SHORT: owe ONE-price
        return won ? shares * profitIfPaid : -(shares * lossIfNot);
    }

    /// @notice What to do when stage `stageIndex` of `stageCount` resolves.
    function onResolve(uint stageIndex, uint stageCount, bool won)
        internal
        pure
        returns (Action)
    {
        if (!won) return Action.ABORT; // lose any leg -> call the whole thing off
        bool isFinalStage = stageIndex + 1 == stageCount;
        return isFinalStage ? Action.COMPLETE : Action.OPEN_NEXT;
    }
}

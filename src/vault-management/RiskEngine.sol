// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

/// @title RiskEngine — scenario max-loss over discrete event outcomes
/// @notice OneBook core IP (PRD §6.1, §6.3). Replaces slic RiskValuation's per-token price shocks
///         with max-loss enumerated over feasible resolution worlds. Rounding is always against the
///         user (PRD §6.1); the caller adds the buffer (§6.5).
/// @dev Supports both:
///        (1) Constraint-netted books — XOR_WINNER / PARTITION shrink joint max-loss when
///            outcomes cannot all go bad together.
///        (2) Various / staggered legs — no constraint ⇒ independent worst case (§6.2.4).
///            Conditional staging (cancel B if A loses, recycle if A wins) is §6.7 policy
///            applied after resolution; it must never pre-credit collateral into maxLoss.
///      TDD scaffold — signatures + types only. `maxLoss` is deliberately unimplemented (red).
library RiskEngine {
    uint internal constant ONE = 1e6; // $1 payout / USDC unit scale (6 decimals)

    enum Side {
        LONG,
        SHORT
    }

    /// @notice INDEPENDENT is the conservative default (PRD §6.2.4): outcomes assumed jointly worst.
    enum Kind {
        INDEPENDENT,
        XOR_WINNER, // at most one YES in the set  (§6.2.1)
        PARTITION // exactly one YES in the set   (§6.2.2)
    }

    /// @param outcomeId which market/bracket this leg is on
    /// @param side LONG (bought Yes) or SHORT (sold Yes)
    /// @param size share count; each share pays ONE (=$1) if the outcome resolves YES
    /// @param price entry price in 1e6 units (e.g. $0.40 = 400_000)
    struct Leg {
        uint outcomeId;
        Side side;
        uint size;
        uint price;
    }

    struct Constraint {
        Kind kind;
        uint[] outcomeIds;
    }

    /// @notice max over feasible worlds of (−bookPnL), in 1e6 units.
    ///         Positive => collateral the book must cover. Negative => guaranteed profit.
    /// @dev Enumerates feasible worlds under the given constraints. INDEPENDENT outcomes (any not
    ///      named by a constraint) are each free to resolve worst-case. Not implemented yet.
    function maxLoss(Leg[] memory legs, Constraint[] memory constraints)
        internal
        pure
        returns (int)
    {
        // Outcome universe = legs' ids ∪ constraints' ids. Un-legged partition brackets must be
        // included: the world where one of them wins is where both shorts pay off (§6.4 McD +$91).
        uint universeCap = legs.length;
        for (uint c; c < constraints.length; c++) {
            universeCap += constraints[c].outcomeIds.length;
        }
        uint[] memory outcomeUniverse = new uint[](universeCap);
        uint outcomeCount;
        for (uint leg; leg < legs.length; leg++) {
            outcomeCount = _insertUnique(
                outcomeUniverse, outcomeCount, legs[leg].outcomeId
            );
        }
        for (uint c; c < constraints.length; c++) {
            uint[] memory constrainedOutcomes = constraints[c].outcomeIds;
            for (uint k; k < constrainedOutcomes.length; k++) {
                outcomeCount = _insertUnique(
                    outcomeUniverse, outcomeCount, constrainedOutcomes[k]
                );
            }
        }

        // ponytail: naive 2^outcomeCount world enumeration. Fine for MVP book sizes; swap for
        // constraint-aware enumeration (product of per-partition winners) if a book ever exceeds
        // ~20 distinct outcomes.
        require(outcomeCount <= 20, "RiskEngine: too many outcomes");

        int worstLoss = type(int).min;
        bool anyWorldFeasible;
        uint worldCount = uint(1) << outcomeCount;
        for (uint world; world < worldCount; world++) {
            if (!_isFeasible(outcomeUniverse, outcomeCount, constraints, world))
            continue;
            int lossInWorld =
                -_bookPnl(legs, outcomeUniverse, outcomeCount, world);
            if (lossInWorld > worstLoss) worstLoss = lossInWorld;
            anyWorldFeasible = true;
        }
        require(anyWorldFeasible, "RiskEngine: no feasible world");
        return worstLoss;
    }

    /// @dev insert `outcomeId` into `universe[0:count]` if absent; returns the new count.
    function _insertUnique(
        uint[] memory universe,
        uint count,
        uint outcomeId
    ) private pure returns (uint) {
        for (uint i; i < count; i++) {
            if (universe[i] == outcomeId) return count;
        }
        universe[count] = outcomeId;
        return count + 1;
    }

    /// @dev index of `outcomeId` within `universe[0:count]`.
    function _indexOf(
        uint[] memory universe,
        uint count,
        uint outcomeId
    ) private pure returns (uint) {
        for (uint i; i < count; i++) {
            if (universe[i] == outcomeId) return i;
        }
        return type(uint).max; // unreachable: every leg/constraint outcome was inserted
    }

    /// @dev in `world` (one bit per outcome index), did the outcome at `outcomeIndex` resolve YES?
    function _resolvedYes(uint world, uint outcomeIndex)
        private
        pure
        returns (bool)
    {
        return (world >> outcomeIndex) & 1 == 1;
    }

    /// @dev does `world` satisfy every constraint?
    function _isFeasible(
        uint[] memory universe,
        uint count,
        Constraint[] memory constraints,
        uint world
    ) private pure returns (bool) {
        for (uint c; c < constraints.length; c++) {
            Constraint memory constraint = constraints[c];
            uint yesCount;
            for (uint k; k < constraint.outcomeIds.length; k++) {
                uint outcomeIndex =
                    _indexOf(universe, count, constraint.outcomeIds[k]);
                if (_resolvedYes(world, outcomeIndex)) yesCount++;
            }
            if (constraint.kind == Kind.XOR_WINNER && yesCount > 1) {
                return false;
            }
            if (constraint.kind == Kind.PARTITION && yesCount != 1) {
                return false;
            }
            // INDEPENDENT: no restriction
        }
        return true;
    }

    /// @dev signed book PnL in `world`, 1e6 units. Assumes 0 < price < ONE.
    function _bookPnl(
        Leg[] memory legs,
        uint[] memory universe,
        uint count,
        uint world
    ) private pure returns (int pnl) {
        for (uint i; i < legs.length; i++) {
            Leg memory leg = legs[i];
            bool resolvedYes =
                _resolvedYes(world, _indexOf(universe, count, leg.outcomeId));
            int shares = int(leg.size);
            int payoutIfYes = int(ONE - leg.price); // gained per share if it resolves YES
            int paidIfNo = int(leg.price); // lost per share if it resolves NO
            if (leg.side == Side.LONG) {
                pnl += resolvedYes ? shares * payoutIfYes : -(shares * paidIfNo);
            } else {
                pnl += resolvedYes ? -(shares * payoutIfYes) : shares * paidIfNo;
            }
        }
    }
}

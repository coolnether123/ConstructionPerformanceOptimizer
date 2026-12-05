using System.Collections.Generic;
using System.Reflection;
using System.Reflection.Emit;
using ConstructionPerformanceOptimizer.Continuation;
using ConstructionPerformanceOptimizer.Infrastructure;
using ConstructionPerformanceOptimizer.Infrastructure.Transpilers;
using ConstructionPerformanceOptimizer.Scheduling;
using HarmonyLib;
using RimWorld;
using Verse;
using Verse.AI;

namespace ConstructionPerformanceOptimizer.Patches
{
    /// <summary>
    /// Throttles the CanConstruct fail predicate for non-burning zero-cost terrain.
    /// Startup compatibility checks must accept the predicate and its completion guard.
    /// </summary>
    [HarmonyPatch]
    internal static class FinishFrameValidationThrottlePatch
    {
        internal const int ValidationInterval = 15;

        private static readonly MethodInfo CadenceValidator = AccessTools.DeclaredMethod(
            typeof(FinishFrameValidationThrottlePatch),
            nameof(ShouldRunVanillaValidation));

        private static readonly FieldInfo ValidationBuild =
            FinishFrameMethodTargets.ValidationBuildField();

        private static MethodBase TargetMethod() => FinishFrameMethodTargets.ValidationPredicate();

        private static IEnumerable<CodeInstruction> Transpiler(
            IEnumerable<CodeInstruction> instructions,
            MethodBase original,
            ILGenerator generator)
        {
            return FluentTranspiler.Execute(instructions, original, generator, transpiler =>
                transpiler
                    .PrependInstanceFieldGuardOrReturnFalse(
                        ValidationBuild,
                        CadenceValidator));
        }

        private static bool ShouldRunVanillaValidation(Toil build)
        {
            Pawn pawn = build?.actor;
            var frame = pawn?.CurJob?.targetA.Thing as Frame;
            if (frame == null || frame.resourceContainer.Count != 0 || frame.IsBurning() ||
                !FrameContinuation.IsZeroCostTerrain(frame))
            {
                return true;
            }

            // Multiplayer supplies the ticking map's deterministic map tick through
            // TickManager while this toil executes. The stable pawn ID distributes the
            // cadence identically on every peer without consuming random state.
            return ValidationCadence.ShouldValidate(
                Find.TickManager.TicksGame,
                pawn.thingIDNumber,
                ValidationInterval);
        }
    }
}

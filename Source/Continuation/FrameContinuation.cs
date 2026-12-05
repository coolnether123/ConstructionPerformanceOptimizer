using System;
using System.Collections.Generic;
using HarmonyLib;
using RimWorld;
using Verse;
using Verse.AI;
using Verse.AI.Group;
#if RW_LUDEON_TK
using LudeonTK;
#endif

namespace ConstructionPerformanceOptimizer.Continuation
{
    internal static class FrameContinuation
    {
        internal const string Owner = "coolnether123.constructionperformanceoptimizer";
        private const float NearbyRadius = 8f;
        private static readonly JobGiver_Work EmergencyWork = new JobGiver_Work { emergency = true };
        private static readonly JobGiver_SatisfyChemicalNeed ChemicalNeed = new JobGiver_SatisfyChemicalNeed();
#if RW_BIOTECH
        private static readonly JobGiver_GetEnergy_Charger MechRecharge = new JobGiver_GetEnergy_Charger();
        private static readonly JobGiver_BringBabyToSafety BabySafety = new JobGiver_BringBabyToSafety();
        private static readonly JobGiver_Autofeed Autofeed = new JobGiver_Autofeed();
        private static readonly JobGiver_SatifyChemicalDependency ChemicalDependency = new JobGiver_SatifyChemicalDependency();
        private static readonly JobGiver_GetHemogen Hemogen = new JobGiver_GetHemogen();
#endif
        private static Func<Pawn, WorkGiver, bool> canUseWorkGiver;
        private static WorkGiverDef finishFrames;
        private static int nearbyCellCount;
        private static bool installAttempted;
        private static long attempts;
        private static long hits;

        internal static void Install()
        {
            if (installAttempted)
            {
                return;
            }
            installAttempted = true;

            try
            {
                finishFrames = DefDatabase<WorkGiverDef>.GetNamedSilentFail("ConstructFinishFrames");
                var placement = AccessTools.DeclaredMethod(typeof(JobDriver_PlaceNoCostFrame), "MakeNewToils");
                var eligibility = AccessTools.DeclaredMethod(typeof(JobGiver_Work), "PawnCanUseWorkGiver",
                    new[] { typeof(Pawn), typeof(WorkGiver) });
                if (finishFrames == null || placement == null)
                {
                    throw new InvalidOperationException("The placement driver or finish-frame work giver is unavailable.");
                }

                if (eligibility == null)
                {
                    throw new InvalidOperationException("Vanilla's work-giver eligibility method is unavailable.");
                }
                // This calls ShouldSkip in every supported version.
                canUseWorkGiver = (Func<Pawn, WorkGiver, bool>)Delegate.CreateDelegate(
                    typeof(Func<Pawn, WorkGiver, bool>), new JobGiver_Work(), eligibility);
                nearbyCellCount = GenRadial.NumCellsInRadius(NearbyRadius);
                new Harmony(Owner).Patch(placement, postfix: new HarmonyMethod(typeof(FrameContinuation),
                    nameof(AppendContinuationToil)) { priority = Priority.Last });
                Log.Message("[Construction Performance Optimizer] Frame continuation active.");
            }
            catch (Exception ex)
            {
                Log.Warning("[Construction Performance Optimizer] Frame continuation unavailable: " + ex.Message);
            }
        }

        private static IEnumerable<Toil> AppendContinuationToil(IEnumerable<Toil> __result,
            JobDriver_PlaceNoCostFrame __instance)
        {
            foreach (Toil toil in __result)
            {
                yield return toil;
            }

            Pawn pawn = __instance.pawn;
#if RW_UNPOOLED_TOIL
            Toil continuation = new Toil();
#else
            Toil continuation = ToilMaker.MakeToil(nameof(FrameContinuation));
#endif
            continuation.initAction = () => TryContinue(pawn);
            continuation.defaultCompleteMode = ToilCompleteMode.Instant;
            yield return continuation;
        }

        internal static void TryContinue(Pawn pawn)
        {
#if RW_1_0
            if (attempts > 0 && (attempts & 255) == 0 && Prefs.DevMode)
            {
                LogContinuationCounts();
            }
#endif
            attempts++;
            Job placement = pawn.CurJob;
            if (placement == null || placement.def != JobDefOf.PlaceNoCostFrame || placement.playerForced ||
                pawn.jobs.jobQueue.Count != 0 || pawn.mindState.priorityWork.IsPrioritized ||
                pawn.Drafted || pawn.InMentalState || pawn.mindState.duty != null || pawn.GetLord() != null ||
                !(placement.targetA.Thing is Frame placed) || !placed.Spawned ||
                !(placed.def.entityDefToBuild is TerrainDef) || placed.Map != pawn.Map ||
                !ScheduleAllowsWork(pawn, placement) || NeedsInterrupt(pawn))
            {
                return;
            }

            var workGivers = pawn.workSettings?.EverWork == true ? pawn.workSettings.WorkGiversInOrderNormal : null;
            WorkGiver_Scanner scanner = null;
            if (workGivers != null)
            {
                for (int i = 0; i < workGivers.Count; i++)
                {
                    if (workGivers[i].def == finishFrames)
                    {
                        scanner = workGivers[i] as WorkGiver_Scanner;
                        break;
                    }
                }
            }
            if (scanner == null || !canUseWorkGiver(pawn, scanner))
            {
                return;
            }

            Job next = FinishJob(pawn, scanner, placed);
            if (next == null)
            {
                next = FindNearbyJob(pawn, scanner, placed);
            }
            if (next == null)
            {
                return;
            }
            if (HasEmergency(pawn))
            {
                ReturnUnusedJob(next);
                return;
            }

#if RW_1_0
            // RimWorld 1.0 keeps the active job's source on the pawn.
            pawn.jobs.StartJob(next, JobCondition.Succeeded, jobGiver: pawn.mindState.lastJobGiver,
                cancelBusyStances: false, thinkTree: pawn.mindState.lastJobGiverThinkTree,
                tag: finishFrames.tagToGive);
#else
            next.workGiverDef = finishFrames;
            pawn.jobs.StartJob(next, JobCondition.Succeeded, jobGiver: placement.jobGiver,
                cancelBusyStances: false, thinkTree: placement.jobGiverThinkTree,
                canReturnCurJobToPool: true, tag: finishFrames.tagToGive);
#endif
            if (pawn.CurJob == next)
            {
                hits++;
            }
        }

        private static bool NeedsInterrupt(Pawn pawn)
        {
            var needs = pawn.needs;
            var hediffs = pawn.health?.hediffSet;
            if (needs == null || hediffs?.HasTemperatureInjury(TemperatureInjuryStage.Serious) == true ||
                (needs.food != null && needs.food.CurLevelPercentage < pawn.RaceProps.FoodLevelPercentageWantEat) ||
                (needs.rest != null && needs.rest.CurLevel < 0.3f) ||
                (needs.joy != null && needs.joy.CurLevel < 0.35f))
            {
                return true;
            }

#if RW_BIOTECH
            if (ModsConfig.BiotechActive)
            {
                if (pawn.IsColonyMech)
                {
                    return pawn.GetMechControlGroup()?.WorkMode != MechWorkModeDefOf.Work ||
                        MechRecharge.GetPriority(pawn) > 0f;
                }
                if (pawn.RaceProps.Humanlike && (hediffs?.InLabor() == true ||
                    HasJob(pawn, BabySafety) || HasJob(pawn, Autofeed) || HasPriorityJob(pawn, ChemicalDependency) ||
                    HasPriorityJob(pawn, Hemogen)))
                {
                    return true;
                }
            }
#endif
            return HasPriorityJob(pawn, ChemicalNeed);
        }

        private static bool HasPriorityJob(Pawn pawn, ThinkNode_JobGiver giver)
        {
            // These needs outrank work at every timetable assignment that permits continuation.
            return giver.GetPriority(pawn) > 0f && HasJob(pawn, giver);
        }

        private static bool HasJob(Pawn pawn, ThinkNode_JobGiver giver)
        {
            ThinkResult result = giver.TryIssueJobPackage(pawn, default(JobIssueParams));
            if (!result.IsValid)
            {
                return false;
            }
            ReturnUnusedJob(result.Job);
            return true;
        }

        private static bool ScheduleAllowsWork(Pawn pawn, Job placement)
        {
            var timetable = pawn.timetable;
            if (timetable == null)
            {
                return true;
            }

            // The job's start tick is serialized. Toils can be rebuilt mid-job on load or join.
            int dayTick = GenLocalDate.DayTick(pawn);
            int elapsed = Find.TickManager.TicksGame - placement.startTick;
            if (placement.startTick < 0 || elapsed < 0 || elapsed > dayTick % GenDate.TicksPerHour)
            {
                return false;
            }

            int hour = dayTick / GenDate.TicksPerHour;
            TimeAssignmentDef current = timetable.GetAssignment(hour);
            return (current == TimeAssignmentDefOf.Anything || current == TimeAssignmentDefOf.Work) &&
                current == timetable.GetAssignment((hour + 23) % 24) &&
                current == timetable.GetAssignment((hour + 1) % 24);
        }

        private static bool HasEmergency(Pawn pawn)
        {
            // Vanilla checks this pawn's enabled givers, target eligibility and reachability.
            // It also includes urgent self-tending and emergency bed jobs.
            if (pawn.workSettings.WorkGiversInOrderEmergency.Count == 0)
            {
                return false;
            }
            ThinkResult emergency;
#if RW_1_0
            // The 1.0 work scan records its selected work type on the pawn.
            var lastWorkType = pawn.mindState.lastGivenWorkType;
            try
            {
                emergency = EmergencyWork.TryIssueJobPackage(pawn, default(JobIssueParams));
            }
            finally
            {
                pawn.mindState.lastGivenWorkType = lastWorkType;
            }
#else
            emergency = EmergencyWork.TryIssueJobPackage(pawn, default(JobIssueParams));
#endif
            if (!emergency.IsValid)
            {
                return false;
            }
            ReturnUnusedJob(emergency.Job);
            return true;
        }

        private static Job FinishJob(Pawn pawn, WorkGiver_Scanner scanner, Frame frame, bool checkReach = false)
        {
            if (frame.IsForbidden(pawn) || !frame.Position.InAllowedArea(pawn) ||
                frame.IsBurning() || frame.Position.GetDangerFor(pawn, frame.Map) != Danger.None ||
#if !RW_LUDEON_TK
                frame.MaterialsNeeded().Count != 0 ||
#else
                !frame.IsCompleted() ||
#endif
                !pawn.CanReserve(frame) || (checkReach && !pawn.CanReach(frame, scanner.PathEndMode, Danger.None)) ||
                !scanner.HasJobOnThing(pawn, frame, forced: false))
            {
                return null;
            }

            Job job = scanner.JobOnThing(pawn, frame, forced: false);
            if (job != null && job.def == JobDefOf.FinishFrame && job.targetA.Thing == frame && !job.playerForced)
            {
                return job;
            }
            ReturnUnusedJob(job);
            return null;
        }

        private static Job FindNearbyJob(Pawn pawn, WorkGiver_Scanner scanner, Frame placed)
        {
            Map map = pawn.Map;
            for (int i = 0; i < nearbyCellCount; i++)
            {
                IntVec3 cell = pawn.Position + GenRadial.RadialPattern[i];
                if (!cell.InBounds(map))
                {
                    continue;
                }

                List<Thing> things = cell.GetThingList(map);
                for (int j = 0; j < things.Count; j++)
                {
                    if (things[j] is Frame frame && frame != placed && frame.Position == cell &&
                        frame.Faction == pawn.Faction && IsZeroCostTerrain(frame))
                    {
                        Job job = FinishJob(pawn, scanner, frame, checkReach: true);
                        if (job != null)
                        {
                            return job;
                        }
                    }
                }
            }
            return null;
        }

        internal static bool IsZeroCostTerrain(Frame frame)
        {
            if (!(frame.def.entityDefToBuild is TerrainDef terrain))
            {
                return false;
            }
#if !RW_LUDEON_TK
            return terrain.CostListAdjusted(frame.Stuff)?.Count == 0;
#else
            return frame.TotalMaterialCost().Count == 0;
#endif
        }

        private static void ReturnUnusedJob(Job job)
        {
#if !RW_1_0
            if (job != null)
            {
                JobMaker.ReturnToPool(job);
            }
#endif
        }

#if !RW_1_0
        [DebugAction("Construction Performance Optimizer", "Log continuation counts")]
#endif
        internal static void LogContinuationCounts()
        {
            Log.Message("[Construction Performance Optimizer] continuation attempts=" + attempts + " hits=" + hits);
        }
    }
}

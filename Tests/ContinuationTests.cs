using System;
using System.Collections.Generic;
using ConstructionPerformanceOptimizer.Continuation;
using HarmonyLib;
using RimWorld;
using Verse;
using Verse.AI;

FrameContinuation.Install();
FrameContinuation.Install();
Require(Harmony.InstallCount == 1, "Install must add exactly one patch across two calls.");

var declines = new (string Name, Action<Pawn, Frame> Arrange)[]
{
    ("queued job", (p, f) => p.jobs.jobQueue.Add(new Job())),
    ("player forced", (p, f) => p.CurJob.playerForced = true),
    ("priority work", (p, f) => p.mindState.priorityWork.IsPrioritized = true),
    ("work giver disabled", (p, f) => p.workSettings.WorkGiversInOrderNormal.Clear()),
    ("work giver unavailable", (p, f) => p.workSettings.WorkGiversInOrderNormal[0].Allowed = false),
    ("work giver skips pawn", (p, f) => p.workSettings.WorkGiversInOrderNormal[0].Skip = true),
    ("HasJobOnThing false", (p, f) => f.HasJob = false),
    ("JobOnThing null", (p, f) => f.OffersJob = false),
    ("JobOnThing offers prerequisite job", (p, f) => f.OfferedDef = new JobDef()),
    ("JobOnThing changes target", (p, f) => f.OfferedTarget = new Frame()),
    ("JobOnThing offers forced work", (p, f) => f.OfferedForced = true),
    ("forbidden target", (p, f) => f.Forbidden = true),
    ("target outside allowed area", (p, f) => p.playerSettings.EffectiveAreaRestrictionInPawnCurrentMap = new Area()),
    ("danger at target", (p, f) => p.Map.Dangers[f.Position] = Danger.Some),
    ("target on fire", (p, f) => f.Burning = true),
    ("target already reserved", (p, f) => f.Reservable = false),
    ("drafted", (p, f) => p.Drafted = true),
    ("mental state", (p, f) => p.InMentalState = true),
    ("lord duty", (p, f) => p.mindState.duty = new object()),
    ("belongs to a lord", (p, f) => p.Lord = new object()),
    ("food below threshold", (p, f) => p.needs.food.CurLevel = p.RaceProps.FoodLevelPercentageWantEat - 0.001f),
    ("rest below threshold", (p, f) => p.needs.rest.CurLevel = 0.299f),
    ("joy below threshold", (p, f) => p.needs.joy.CurLevel = 0.349f),
    ("schedule edited during this hour", (p, f) => p.timetable.SetAssignment(12, TimeAssignmentDefOf.Work)),
    ("schedule just changed", (p, f) => p.timetable.SetAssignment(11, TimeAssignmentDefOf.Sleep)),
    ("schedule about to change", (p, f) => p.timetable.SetAssignment(13, TimeAssignmentDefOf.Sleep)),
    ("schedule set to sleep", (p, f) => p.timetable = new Timetable(TimeAssignmentDefOf.Sleep)),
    ("home fire", (p, f) => AddFire(p, new IntVec3(2), home: true)),
    ("burning pawn in home area", (p, f) =>
    {
        p.Map.areaManager.Home.Cells.Add(new IntVec3(2));
        p.Map.listerThings.Fires.Add(new Fire { Position = new IntVec3(3), parent = new Pawn { Position = new IntVec3(2) } });
    }),
    ("pending tending", (p, f) => p.Map.mapPawns.AllPawnsSpawned.Add(new Pawn { NeedsTending = true })),
    ("doctor emergency", (p, f) => p.EmergencyJob = new Job { def = JobDefOf.Rescue }),
    ("firefighting emergency", (p, f) => p.EmergencyJob = new Job { def = JobDefOf.BeatFire })
};

foreach (var (name, arrange) in declines)
{
    var (pawn, placed) = CreatePlacement();
    TimeAssignmentDef assigned = pawn.timetable.GetAssignment(12);
    arrange(pawn, placed);
    if (name == "schedule set to sleep")
    {
        assigned = TimeAssignmentDefOf.Sleep;
    }
    Job placement = pawn.CurJob;
    FrameContinuation.TryContinue(pawn, 12, assigned);
    Require(pawn.CurJob == placement && pawn.jobs.Starts == 0, name);
}

var (builder, first) = CreatePlacement();
AddFrame(builder, 0);
AddFire(builder, new IntVec3(3), home: false);
builder.needs.food.CurLevel = builder.RaceProps.FoodLevelPercentageWantEat;
builder.needs.rest.CurLevel = 0.3f;
builder.needs.joy.CurLevel = 0.35f;
FrameContinuation.TryContinue(builder, 12, TimeAssignmentDefOf.Anything);
Require(builder.jobs.Starts == 1 && builder.CurJob.targetA.Thing == first &&
    builder.CurJob.def == JobDefOf.FinishFrame && !builder.CurJob.playerForced &&
    builder.CurJob.workGiverDef == DefDatabase<WorkGiverDef>.Value &&
    builder.jobs.Tag == DefDatabase<WorkGiverDef>.Value.tagToGive &&
    builder.jobs.EndCondition == JobCondition.Succeeded, "Finish the placed frame at the interruption thresholds.");

var (fallback, placedFrame) = CreatePlacement();
placedFrame.HasJob = false;
AddFrame(fallback, 0).Reachable = false;
Frame nearest = AddFrame(fallback, -1);
AddFrame(fallback, 2);
FrameContinuation.TryContinue(fallback, 12, TimeAssignmentDefOf.Anything);
Require(fallback.jobs.Starts == 1 && fallback.CurJob.targetA.Thing == nearest,
    "Use the nearest reachable eligible frame after the placed frame is rejected.");

FrameContinuation.LogContinuationCounts();
Require(Log.LastMessage.EndsWith("attempts=" + (declines.Length + 2) + " hits=2"), "Count attempts and successful starts.");
Console.WriteLine($"Passed {declines.Length} decline cases, 2 handoffs, install idempotency and hit counts.");

static void Require(bool outcome, string name)
{
    if (!outcome)
    {
        throw new InvalidOperationException("Failed: " + name);
    }
}

static (Pawn, Frame) CreatePlacement()
{
    var pawn = new Pawn();
    pawn.workSettings.WorkGiversInOrderNormal.Add(new WorkGiver_Scanner { def = DefDatabase<WorkGiverDef>.Value });
    Frame frame = AddFrame(pawn, 1);
    pawn.jobs.Job = new Job { def = JobDefOf.PlaceNoCostFrame, targetA = new LocalTargetInfo(frame) };
    return (pawn, frame);
}

static Frame AddFrame(Pawn pawn, int x)
{
    var frame = new Frame { Position = new IntVec3(x), Map = pawn.Map, def = new ThingDef { entityDefToBuild = new TerrainDef() } };
    pawn.Map.Things[frame.Position] = new List<Thing> { frame };
    return frame;
}

static void AddFire(Pawn pawn, IntVec3 position, bool home)
{
    pawn.Map.listerThings.Fires.Add(new Fire { Position = position });
    if (home)
    {
        pawn.Map.areaManager.Home.Cells.Add(position);
    }
}

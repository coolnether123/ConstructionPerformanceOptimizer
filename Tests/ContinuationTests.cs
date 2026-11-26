using System;
using System.Collections.Generic;
using System.Linq;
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
    ("work settings unavailable", (p, f) => p.workSettings.EverWork = false),
    ("work giver unavailable", (p, f) => p.workSettings.WorkGiversInOrderNormal[0].Allowed = false),
    ("work giver skips pawn", (p, f) => p.workSettings.WorkGiversInOrderNormal[0].Skip = true),
    ("HasJobOnThing false", (p, f) => f.HasJob = false),
    ("JobOnThing null", (p, f) => f.OffersJob = false),
    ("JobOnThing offers prerequisite job", (p, f) => f.OfferedDef = new JobDef()),
    ("JobOnThing changes target", (p, f) => f.OfferedTarget = new Frame()),
    ("JobOnThing offers forced work", (p, f) => f.OfferedForced = true),
    ("forbidden target", (p, f) => f.Forbidden = true),
    ("target outside allowed area", (p, f) => RestrictArea(p, new IntVec3(-2))),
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
    ("needs tracker absent", (p, f) => p.needs = null),
    ("serious temperature injury", (p, f) => p.health.hediffSet.TemperatureStage = TemperatureInjuryStage.Serious),
    ("chemical addiction with drugs available", (p, f) =>
    {
        p.needs.ChemicalDesire = true;
        p.ChemicalJobAvailable = true;
    }),
#if RW_BIOTECH
    ("mech below auto-recharge threshold", (p, f) => SetUpMech(p, 14.89f)),
    ("mech in a non-work mode", (p, f) => SetUpMech(p, 16f).WorkMode = new object()),
    ("mech with no control group", (p, f) => p.IsColonyMech = true),
    ("colonist in labor", (p, f) => p.health.hediffSet.Labor = true),
    ("urgent breastfeeding job", (p, f) => p.AutofeedJobAvailable = true),
    ("baby needs bringing to safety", (p, f) => p.BabySafetyJobAvailable = true),
    ("chemical dependency with drugs available", (p, f) =>
    {
        p.DependencyDue = true;
        p.DependencyJobAvailable = true;
    }),
    ("low hemogen with a source available", (p, f) =>
    {
        p.HemogenGene = true;
        p.HemogenJobAvailable = true;
    }),
#endif
    ("current schedule edited to a different assignment", (p, f) => p.timetable.SetAssignment(12, TimeAssignmentDefOf.Work)),
    ("placement started in an earlier hour", (p, f) => p.CurJob.startTick -= 101),
    ("placement started a day ago", (p, f) => p.CurJob.startTick -= 24 * GenDate.TicksPerHour),
    ("placement has no valid saved start tick", (p, f) => p.CurJob.startTick = -1),
    ("schedule just changed", (p, f) => p.timetable.SetAssignment(11, TimeAssignmentDefOf.Sleep)),
    ("schedule about to change", (p, f) => p.timetable.SetAssignment(13, TimeAssignmentDefOf.Sleep)),
    ("schedule set to sleep", (p, f) => p.timetable = new Timetable(TimeAssignmentDefOf.Sleep)),
    ("reachable home fire for this firefighter", (p, f) =>
    {
        EnableFirefighting(p);
        AddFire(p, new IntVec3(2), home: true);
    }),
    ("urgent reachable patient for this doctor", (p, f) =>
    {
        EnableDoctoring(p);
        p.Map.mapPawns.AllPawnsSpawned.Add(new Pawn { NeedsTending = true, UrgentTending = true });
    })
};

int attempts = 0;
foreach (var (name, arrange) in declines)
{
    var (pawn, placed) = CreatePlacement();
    arrange(pawn, placed);
    ExpectDecline(pawn, name);
}

var nearbyDeclines = new (string Name, Action<Pawn, Frame> Arrange, bool ReachesPathing)[]
{
    ("material-backed building", (p, f) => f.def.entityDefToBuild = new ThingDef(), false),
    ("supplied terrain requiring materials", (p, f) => ((TerrainDef)f.def.entityDefToBuild).HasMaterialCost = true, false),
    ("supplied stuffable terrain", (p, f) => f.Stuff = new ThingDef(), false),
    ("incomplete frame", (p, f) => f.Completed = false, false),
    ("different faction", (p, f) => f.Faction = new object(), false),
    ("forbidden", (p, f) => f.Forbidden = true, false),
    ("outside allowed area", (p, f) => RestrictArea(p, new IntVec3(-2)), false),
    ("dangerous", (p, f) => p.Map.Dangers[f.Position] = Danger.Some, false),
    ("burning", (p, f) => f.Burning = true, false),
    ("unreservable", (p, f) => f.Reservable = false, false),
    ("out of bounds", (p, f) => p.Map.OutOfBounds.Add(f.Position), false),
    ("past eight cells", (p, f) => { f.HasJob = false; AddFrame(p, 9); }, true),
    ("non-root cell", (p, f) => f.Position = new IntVec3(3), false),
    ("unreachable", (p, f) => f.Reachable = false, true),
    ("scanner rejects", (p, f) => f.HasJob = false, true),
    ("scanner issues different job", (p, f) => f.OfferedDef = new JobDef(), true)
};

foreach (var (name, arrange, reachesPathing) in nearbyDeclines)
{
    var (pawn, placed) = CreatePlacement();
    placed.HasJob = false;
    Frame nearby = AddFrame(pawn, 2);
    EnableDoctoring(pawn);
    arrange(pawn, nearby);
    ExpectDecline(pawn, "nearby " + name);
    Require(pawn.ReachChecks == (reachesPathing ? 1 : 0), "pathing order for nearby " + name);
    Require(pawn.EmergencyChecks == 0, "no emergency scan without a finish candidate");
}

var (builder, first) = CreatePlacement();
AddFrame(builder, 0);
AddFire(builder, new IntVec3(3), home: false);
EnableFirefighting(builder);
EnableDoctoring(builder);
builder.Map.mapPawns.AllPawnsSpawned.Add(new Pawn { NeedsTending = true });
builder.playerSettings.EffectiveAreaRestrictionInPawnCurrentMap = new Area();
builder.needs.ChemicalDesire = true;
builder.health.hediffSet.TemperatureStage = TemperatureInjuryStage.Initial;
builder.needs.food.CurLevel = builder.RaceProps.FoodLevelPercentageWantEat;
builder.needs.rest.CurLevel = 0.3f;
builder.needs.joy.CurLevel = 0.35f;
ThinkNode originalGiver = builder.mindState.lastJobGiver;
ThinkTreeDef originalTree = builder.mindState.lastJobGiverThinkTree;
#if !RW_1_0
originalGiver = builder.CurJob.jobGiver;
originalTree = builder.CurJob.jobGiverThinkTree;
#endif
RunContinuation(builder);
Require(builder.jobs.Starts == 1 && builder.CurJob.targetA.Thing == first &&
    builder.CurJob.def == JobDefOf.FinishFrame && !builder.CurJob.playerForced &&
    builder.jobs.Source == originalGiver && builder.jobs.Tree == originalTree &&
    builder.jobs.Tag == DefDatabase<WorkGiverDef>.Value.tagToGive &&
    builder.jobs.EndCondition == JobCondition.Succeeded, "Finish the placed frame at the interruption thresholds.");
Require(builder.workSettings.WorkGiversInOrderNormal[0].SkipCalls == 1, "Ask vanilla eligibility just once.");
#if RW_1_0
Require(!builder.jobs.ReturnToPool, "Legacy StartJob has no pool flag.");
#else
Require(builder.jobs.ReturnToPool && builder.CurJob.workGiverDef == DefDatabase<WorkGiverDef>.Value,
    "Return the placement job to the pool and retain the finish giver.");
#endif

var (fallback, placedFrame) = CreatePlacement();
placedFrame.HasJob = false;
AddFrame(fallback, 0).Reachable = false;
Frame nearest = AddFrame(fallback, -1);
AddFrame(fallback, 2);
RunContinuation(fallback);
Require(fallback.jobs.Starts == 1 && fallback.CurJob.targetA.Thing == nearest,
    "Use the nearest reachable eligible frame after the placed frame is rejected.");

int handoffs = 2;
var (atRadius, placedAtRadius) = CreatePlacement();
placedAtRadius.HasJob = false;
Frame edge = AddFrame(atRadius, 8);
RunContinuation(atRadius);
Require(atRadius.CurJob.targetA.Thing == edge, "Accept an eligible frame at the eight-cell boundary.");
handoffs++;

var (unavailableEmergencies, _) = CreatePlacement();
EnableFirefighting(unavailableEmergencies).Allowed = false;
EnableDoctoring(unavailableEmergencies);
AddFire(unavailableEmergencies, new IntVec3(2), home: true);
unavailableEmergencies.Map.mapPawns.AllPawnsSpawned.Add(
    new Pawn { NeedsTending = true, UrgentTending = true, Reachable = false });
RunContinuation(unavailableEmergencies);
Require(unavailableEmergencies.jobs.Starts == 1, "Ignore fires this pawn cannot fight and unreachable patients.");
handoffs++;

foreach (bool crossedHour in new[] { false, true })
{
    var (uninterrupted, _) = CreatePlacement();
    var (reloaded, _) = CreatePlacement();
    var originalToil = SetupToils(uninterrupted);
    // Change the timetable after the original toils existed. Rebuilt toils see the same saved job.
    foreach (Pawn pawn in new[] { uninterrupted, reloaded })
    {
        pawn.timetable = new Timetable(TimeAssignmentDefOf.Work);
        if (crossedHour)
        {
            pawn.DayTick += GenDate.TicksPerHour - 75;
            pawn.CurJob.startTick -= 50;
        }
    }
    Toil rebuiltToil = SetupToils(reloaded);
    originalToil.initAction();
    rebuiltToil.initAction();
    attempts += 2;
    int expected = crossedHour ? 0 : 1;
    Require(uninterrupted.jobs.Starts == expected && reloaded.jobs.Starts == expected,
        crossedHour ? "Both toil sequences decline after crossing an hour." : "Rebuilding after a timetable edit produces the same handoff.");
    handoffs += 2 * expected;
}

#if RW_BIOTECH
var (mech, _) = CreatePlacement();
SetUpMech(mech, 14.9f);
RunContinuation(mech);
Require(mech.jobs.Starts == 1, "Continue at vanilla's recharge threshold including its 0.1 tolerance.");
handoffs++;

var (noBiotech, _) = CreatePlacement();
ModsConfig.BiotechActive = false;
noBiotech.health.hediffSet.Labor = true;
noBiotech.AutofeedJobAvailable = true;
noBiotech.BabySafetyJobAvailable = true;
noBiotech.DependencyDue = noBiotech.DependencyJobAvailable = true;
noBiotech.HemogenGene = noBiotech.HemogenJobAvailable = true;
RunContinuation(noBiotech);
ModsConfig.BiotechActive = true;
Require(noBiotech.jobs.Starts == 1, "Skip DLC-gated checks with Biotech off.");
handoffs++;
#endif

FrameContinuation.LogContinuationCounts();
Require(Log.LastMessage.EndsWith($"attempts={attempts} hits={handoffs}"), "Count attempts and successful starts.");
#if RW_1_0
const string era = "1.0";
#elif RW_UNPOOLED_TOIL
const string era = "1.4";
#else
const string era = "1.5+";
#endif
Console.WriteLine($"Passed {attempts - handoffs} declines and {handoffs} handoffs ({era}), original and rebuilt toils, install idempotency and hit counts.");

void RunContinuation(Pawn pawn)
{
    attempts++;
    FrameContinuation.TryContinue(pawn);
}

void ExpectDecline(Pawn pawn, string name)
{
    Job originalJob = pawn.CurJob;
#if RW_1_0
    object originalWorkType = pawn.mindState.lastGivenWorkType;
#endif
    RunContinuation(pawn);
    Require(pawn.CurJob == originalJob && pawn.jobs.Starts == 0, name);
#if RW_1_0
    Require(pawn.mindState.lastGivenWorkType == originalWorkType, "Emergency probe preserves the active work type.");
#endif
}

static Toil SetupToils(Pawn pawn)
{
    var vanilla = new Toil();
    var driver = new JobDriver_PlaceNoCostFrame { pawn = pawn };
    var sequence = (IEnumerable<Toil>)Harmony.Postfix.Invoke(null, new object[] { new[] { vanilla }, driver });
    var toils = sequence.ToArray();
    Require(toils.Length == 2 && toils[0] == vanilla && toils[1].defaultCompleteMode == ToilCompleteMode.Instant &&
        pawn.jobs.Starts == 0, "Keep vanilla toils and add one inert instant toil during setup.");
    return toils[1];
}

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
    pawn.mindState.lastJobGiver = new ThinkNode();
    pawn.mindState.lastJobGiverThinkTree = new ThinkTreeDef();
    pawn.workSettings.WorkGiversInOrderNormal.Add(new WorkGiver_Scanner { def = DefDatabase<WorkGiverDef>.Value });
    Frame frame = AddFrame(pawn, 1);
    pawn.jobs.Job = new Job
    {
        def = JobDefOf.PlaceNoCostFrame,
        targetA = new LocalTargetInfo(frame),
        startTick = Find.TickManager.TicksGame,
#if !RW_1_0
        jobGiver = new ThinkNode(),
        jobGiverThinkTree = new ThinkTreeDef()
#endif
    };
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

static void RestrictArea(Pawn pawn, IntVec3 cell)
{
    var area = new Area();
    area.Cells.Add(cell);
    pawn.playerSettings.EffectiveAreaRestrictionInPawnCurrentMap = area;
}

static WorkGiver EnableFirefighting(Pawn pawn)
{
    var giver = new WorkGiver
    {
        OffersEmergency = p => p.Map.listerThings.Fires.Exists(f => f.Reachable && p.Map.areaManager.Home[f.Position])
    };
    pawn.workSettings.WorkGiversInOrderEmergency.Add(giver);
    return giver;
}

static void EnableDoctoring(Pawn pawn)
{
    pawn.workSettings.WorkGiversInOrderEmergency.Add(new WorkGiver
    {
        OffersEmergency = p => p.Map.mapPawns.AllPawnsSpawned.Exists(patient =>
            patient.NeedsTending && patient.UrgentTending && patient.Reachable)
    });
}

#if RW_BIOTECH
static MechControlGroup SetUpMech(Pawn pawn, float energy)
{
    pawn.IsColonyMech = true;
    pawn.RaceProps.Humanlike = false;
    pawn.timetable = null;
    pawn.needs.energy = new Need { CurLevel = energy };
    return pawn.ControlGroup = new MechControlGroup();
}
#endif

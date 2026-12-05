using System;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text.Json;
using LudeonTK;
using RimWorld;
using Verse;
using Verse.AI;

public static class ThrottleAttack
{
    static string FileAt(string name) => Path.Combine(GenFilePaths.SaveDataFolderPath, name);
    static string[] Trial => File.ReadAllLines(FileAt("trial.txt"));
    static Pawn Builder => Find.CurrentMap.mapPawns.FreeColonistsSpawned
        .Where(p => !p.Downed && !p.WorkTypeIsDisabled(WorkTypeDefOf.Construction))
        .OrderBy(p => p.thingIDNumber).First();
    static void Tick() => Find.TickManager.DoSingleTick();
    static int Now => Find.TickManager.TicksGame;

    [DebugAction("Construction tests", allowedGameStates = AllowedGameStates.PlayingOnMap)]
    static void PrepareConstructionTrial()
    {
        var spec = Trial;
        var p = Builder;
        var map = p.Map;
        var def = spec[0] == "terrain" ? (BuildableDef)DefDatabase<TerrainDef>.GetNamed("GT_SoilTilled")
            : DefDatabase<ThingDef>.GetNamed(spec[0]);
        var cell = GenRadial.RadialCellsAround(p.Position, 20, false).First(c => c.InBounds(map)
            && c.Standable(map) && c.GetThingList(map).Count == 0 && c.GetTerrain(map) != def
            && GenConstruct.CanBuildOnTerrain(def, c, map, Rot4.North, null, def is ThingDef ? ThingDefOf.WoodLog : null));
        Rand.PushState(4411);
        try
        {
            var f = (Frame)ThingMaker.MakeThing(def.frameDef, def is ThingDef ? ThingDefOf.WoodLog : null);
            f.SetFactionDirect(Faction.OfPlayer);
            GenSpawn.Spawn(f, cell, map);
            foreach (var cost in f.TotalMaterialCost())
            {
                var stack = ThingMaker.MakeThing(cost.thingDef);
                stack.stackCount = cost.count;
                if (!f.resourceContainer.TryAdd(stack)) throw new Exception("Cannot stock frame");
            }
            p.drafter.Drafted = false;
            p.workSettings.SetPriority(WorkTypeDefOf.Construction, 1);
            var job = JobMaker.MakeJob(JobDefOf.FinishFrame, f);
            p.jobs.StartJob(job, JobCondition.InterruptForced);
            int started = Now;
            while (p.CurJob == job && (f.workDone <= 0 || (Now + p.thingIDNumber) % 15 != 0))
            {
                Tick();
                if (Now - started > 5000) throw new Exception("Build toil expired");
            }
            if (p.CurJob != job || !GenConstruct.CanConstruct(f,p)) throw new Exception("No valid working frame");
            if (spec[1] == "precomplete" || spec[1] == "validComplete")
            {
                while ((Now + 1 + p.HashOffset()) % Math.Clamp(p.UpdateRateTicks, 1, 15) != 0)
                    Tick();
                if (p.CurJob != job) throw new Exception("Lost job aligning the final work interval");
            }
            File.WriteAllText(FileAt("prepared.txt"), $"{Now} {p.thingIDNumber} {f.thingIDNumber}");
        }
        finally { Rand.PopState(); }
    }

    [DebugAction("Construction tests", allowedGameStates = AllowedGameStates.PlayingOnMap)]
    static void MeasureConstructionTrial()
    {
        var spec = Trial;
        var p = Builder;
        var map = p.Map;
        var job = p.CurJob;
        int jobId = job.loadID;
        var f = (Frame)job.targetA.Thing;
        var start = Now;
        if (File.ReadAllText(FileAt("prepared.txt")) != $"{Now} {p.thingIDNumber} {f.thingIDNumber}")
            throw new Exception("Starting state changed");
        var cell = f.Position;
        var seed = int.Parse(spec[2]);
        var action = spec[1];
        var toil = (Toil)typeof(JobDriver).GetProperty("CurToil", BindingFlags.NonPublic | BindingFlags.Instance)
            .GetValue(p.jobs.curDriver);
        var original = toil.tickIntervalAction ?? throw new Exception("Missing build interval action");
        if (TutorSystem.TutorialMode || p.Faction != Faction.OfPlayer) throw new Exception("Botch rolls disabled");
        int rolls = 0;
        // The 4976 player construction interval action makes one botch draw per invocation.
        bool selectedDraw = action == "fireBotch" || action == "validBotch";
        // For a directed botch, select a legal RNG state with a low first draw.
        // Keep this challenge separate from the ordinary-seed rate.
        int drawSeed = seed;
        if (selectedDraw)
            while (Rand.ValueSeeded(drawSeed) >= 0.00001f) drawSeed++;
        toil.tickIntervalAction = delta =>
        {
            rolls++;
            if (selectedDraw) Rand.PushState(drawSeed);
            try { original(delta); }
            finally { if (selectedDraw) Rand.PopState(); }
        };
        int Held() => f.resourceContainer.Sum(t => t.stackCount);
        int Loose() => map.listerThings.ThingsOfDef(ThingDefOf.WoodLog).Sum(t => t.stackCount);
        if (action == "precomplete" || action == "validComplete") f.workDone = f.WorkToBuild - 0.001f;
        map.snowGrid.SetDepth(cell, 0.5f);
        map.sandGrid?.SetDepth(cell, 0.5f);
        Rand.PushState(seed);
        try
        {
            switch (action)
            {
                case "precomplete":
                case "fireBotch":
                case "fire": GenSpawn.Spawn(ThingDefOf.Fire, cell, map); break;
                case "forbid": f.SetForbidden(true, false); break;
                case "cancel": f.Destroy(DestroyMode.Cancel); break;
                case "remove": if (Held() > 0) f.resourceContainer[0].SplitOff(1).Destroy(); break;
                case "draft": p.drafter.Drafted = true; break;
                case "priority": p.workSettings.SetPriority(WorkTypeDefOf.Construction, 0); break;
                case "home": map.areaManager.Home[cell] = false; break;
                case "allowed":
                    if (!map.areaManager.TryMakeNewAllowed(out var area)) throw new Exception("No allowed area");
                    area[p.Position] = true;
                    p.playerSettings.AreaRestrictionInPawnCurrentMap = area;
                    break;
                case "pawn":
                    var other = map.mapPawns.FreeColonistsSpawned.First(q => q != p);
                    other.Position = cell;
                    other.Notify_Teleported();
                    break;
                case "validComplete": case "validBotch": case "control": case "reload": break;
                default: throw new Exception("Unknown mutation " + action);
            }
            int held = Held(), loose = Loose();
            float work = f.workDone, xp = p.skills.GetSkill(SkillDefOf.Construction).xpSinceMidnight;
            float snow = map.snowGrid.GetDepth(cell), sand = map.sandGrid?.GetDepth(cell) ?? 0;
            bool valid = f.Spawned && GenConstruct.CanConstruct(f,p);
            while (p.CurJob?.loadID == jobId && Now - start < 15) Tick();
            bool ended = p.CurJob?.loadID != jobId;
            bool completed = f.def.entityDefToBuild is TerrainDef terrain ? cell.GetTerrain(map) == terrain
                : cell.GetEdifice(map)?.def == f.def.entityDefToBuild;
            var result = new { action, frame = spec[0], seed, start, pawn = p.thingIDNumber,
                drawSeed, frameId = f.thingIDNumber, workBefore = work, held, valid, rolls,
                workAdded = f.workDone - work, xpGained = p.skills.GetSkill(SkillDefOf.Construction).xpSinceMidnight - xp,
                botched = cell.GetThingList(map).Any(t => t.def == f.def.entityDefToBuild.blueprintDef),
                heldAfter = Held(), looseBefore = loose, looseAfter = Loose(),
                materialLostOrConsumed = held + loose - Held() - Loose(), completed, ended,
                ticksObserved = Now - start, snowCleared = snow - map.snowGrid.GetDepth(cell),
                sandCleared = sand - (map.sandGrid?.GetDepth(cell) ?? 0) };
            File.WriteAllText(FileAt("result.json"), JsonSerializer.Serialize(result));
        }
        finally { Rand.PopState(); }
    }
}

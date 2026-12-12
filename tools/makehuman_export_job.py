"""MakeHuman 1.3 export job for the Loam rider body. To re-export: copy this file into MakeHuman's
plugins folder (AppData/Local/makehuman-community/makehuman/plugins/9_zz_loam_job.py), run
LOAM_MH_JOB=<repo>/assets/rider ../Python/python.exe makehuman.py from its makehuman folder (it sets
the body up, saves rider.mhm, exports rider.fbx and quits; it does nothing without LOAM_MH_JOB),
remove it again, then run tools/bake_rider_body.gd."""
import os


def load(app):
    out = os.environ.get("LOAM_MH_JOB")
    if not out:
        return
    from PyQt5 import QtCore

    def job():
        log = open(os.path.join(out, "job.log"), "w")
        try:
            import gui3d, getpath, material, mh
            api = gui3d.app.mhapi
            human = gui3d.app.selectedHuman
            human.resetMeshValues()
            human.setGender(1.0)
            human.setAgeYears(25)
            human.setMuscle(0.55)
            human.setWeight(0.45)
            human.setBodyProportions(0.6)
            human.setCaucasian(0.6)
            human.setHeight(0.51)
            human.applyAllTargets()
            log.write("height cm %.1f\n" % human.getHeightCm())
            for cn, c in gui3d.app.categories.items():
                log.write("cat %r: %s\n" % (cn, list(c.tasksByName.keys())))
            GEO = [k for k in gui3d.app.categories if "Eyes" in gui3d.app.categories[k].tasksByName][0]
            POSE = [k for k in gui3d.app.categories if "Skeleton" in gui3d.app.categories[k].tasksByName][0]
            sk = api.ui.getTaskView(POSE, "Skeleton")
            sk.chooseSkeleton(getpath.getSysDataPath("rigs/game_engine.mhskel"))
            for task, f in [("Eyes", "eyes/low-poly/low-poly.mhpxy"), ("Eyebrows", "eyebrows/eyebrow001/eyebrow001.mhclo")]:
                tv = api.ui.getTaskView(GEO, task)
                tv.selectProxy(getpath.getSysDataPath(f))
            for task in ["Eyelashes", "Teeth", "Tongue", "Hair", "Clothes"]:
                try:
                    api.ui.getTaskView(GEO, task).resetSelection()
                except Exception as e:
                    log.write("reset %s: %s\n" % (task, e))
            human.material = material.fromFile(getpath.getSysDataPath("skins/young_caucasian_male/young_caucasian_male.mhmat"))
            human.save(os.path.join(out, "rider.mhm"))
            import importlib, sys
            exp = api.exports.getFBXExporter()
            modname = type(exp).__module__
            log.write("fbx module %s\n" % modname)
            cfg = sys.modules[modname].FbxConfig()
            cfg.feetOnGround = True
            cfg.scale, cfg.unit = 1.0, "meter"
            cfg.binary = True
            cfg.hiddenGeom = False
            cfg.setHuman(human)
            mh2fbx = importlib.import_module(modname.rsplit(".", 1)[0] + ".mh2fbx" if "." in modname else modname + ".mh2fbx")
            mh2fbx.exportFbx(os.path.join(out, "rider.fbx"), cfg)
            log.write("exported\n")
        except Exception:
            import traceback
            log.write(traceback.format_exc())
        log.close()
        os._exit(0)

    QtCore.QTimer.singleShot(6000, job)


def unload(app):
    pass

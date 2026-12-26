"""Generate the unsigned, search-only workflow. Signing is a separate, opt-in step."""
import plistlib
from pathlib import Path
from uuid import uuid4

actions = []
def add(action, **params):
    ident = str(uuid4()).upper()
    actions.append(dict(WFWorkflowActionIdentifier="is.workflow.actions."+action,
                        WFWorkflowActionParameters=dict(params, UUID=ident)))
    return dict(Type="ActionOutput", OutputUUID=ident, OutputName=params["CustomOutputName"]) if "CustomOutputName" in params else None

def token(ref, prefix=""):
    return dict(WFSerializationType="WFTextTokenString", Value=dict(
        string=prefix+"\ufffc", attachmentsByRange={"{%d, 1}" % len(prefix):ref}))

query = add("ask", WFAskActionPrompt="¿Qué quieres buscar en Lupa?", WFInputType="Text",
            CustomOutputName="Consulta")
encoded = add("urlencode", WFEncodeMode="Encode", WFText=token(query), CustomOutputName="Consulta codificada")
url = add("url", WFURLActionURL=token(encoded,"lupa-guim://buscar?q="), CustomOutputName="Búsqueda")
add("openurl", WFInput=dict(WFSerializationType="WFTextTokenAttachment", Value=url))
workflow = dict(WFWorkflowName="Buscar en Lupa", WFWorkflowActions=actions, WFWorkflowTypes=[],
                WFWorkflowClientVersion="3100.0.1", WFWorkflowMinimumClientVersion=900,
                WFWorkflowIcon=dict(WFWorkflowIconStartColor=463140863,WFWorkflowIconGlyphNumber=59511),
                WFWorkflowHasShortcutInputVariables=False, WFWorkflowImportQuestions=[])
Path("Shortcut/Busqueda.plist").write_bytes(plistlib.dumps(workflow))

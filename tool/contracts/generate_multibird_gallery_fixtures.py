"""Build the S1 illustrative contract inputs, never production bird data.

Run explicitly when revising this new proposal. The artifact inventory is
recorded separately after review; this generator never rewrites old contracts.
"""
from copy import deepcopy as clone
from pathlib import Path
import json

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / 'docs/contracts/proposals/multibird-gallery-v1/supplement-1'
TEST = ROOT / 'test/contracts/multibird-gallery-v1'
VERSION = 'multibird-gallery-v1'
RULE = 'completed-detection-min2-v1'
HEADER = 'X-BirdBox-Multibird-Gallery'
MAX = 9007199254740991
SORTS = ['captured_at_desc','captured_at_asc','score_desc','score_asc','confidence_desc','confidence_asc','recommended_desc','filename_asc','filename_desc']
ERRORS = {'INVALID_REQUEST':400,'INVALID_CURSOR':400,'CURSOR_QUERY_MISMATCH':400,'CONTRACT_HEADER_REQUIRED':400,'AUTH_REQUIRED':401,'SESSION_EXPIRED':401,'FORBIDDEN':403,'PROJECT_NOT_FOUND':404,'MULTIBIRD_GALLERY_UNSUPPORTED':404,'PROJECT_SNAPSHOT_CHANGED':409,'GALLERY_CURSOR_EXPIRED':410,'GALLERY_FILTER_UNSUPPORTED':422,'RATE_LIMITED':429,'INTERNAL_ERROR':500,'GALLERY_INDEX_NOT_READY':503,'DEVICE_BUSY':503}
NORMAL = {'bird_count_min':None,'species':None,'search':None,'min_score':None,'min_confidence':None,'tags':[],'keep_state':None,'analysis_state':None,'clarity_state':None,'recognition_state':None,'recommended_only':False,'group_id':None,'scene_id':None}
old_cases = {x['id']:x['value'] for x in json.loads((ROOT/'test/contracts/multibird-v1/fixtures.json').read_text(encoding='utf-8'))['cases']}

def write(path, value):
    path.parent.mkdir(parents=True,exist_ok=True)
    path.write_text(json.dumps(value,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
def obj(props, required=None, extra=False):
    return {'type':'object','properties':props,'required':list(props) if required is None else required,'additionalProperties':extra}
def nullable(s): return {'anyOf':[s,{'type':'null'}]}
ID={'type':'string','minLength':1,'pattern':r'^\S(?:[\s\S]*\S)?$'}
UINT={'type':'integer','minimum':0,'maximum':MAX}
TEXT={**ID,'maxLength':512}
SUMMARY_REF={'$ref':'../../multibird-v1/mb1/multibird-v1.schema.json#/$defs/Summary'}
def ref(name): return {'$ref':'#/$defs/'+name}
def cap(filter=True,counts=True):
    data=clone(old_cases['capabilities_supported'])
    data['data']['multibird_gallery']={'contract_version':VERSION,'classification_rule':RULE,'list_filter':filter,'project_counts':counts,'snapshot_pagination':True,'maximum_page_size':60}
    return data
def normal(q):
    value={k:clone(q.get(k,v)) for k,v in NORMAL.items()}
    for k in ['species','search']:
        if isinstance(value[k],str):value[k]=value[k].strip().lower()
    value['tags']=sorted({v.strip().lower() for v in value['tags']})
    return value
def request(q=None): return {'project_id':'test-project','headers':{'X-Api-Version':'v1',HEADER:VERSION},'query':clone(q or {})}

def make_schemas():
    filter_props={'bird_count_min':{'type':'integer','const':2},'species':TEXT,'search':TEXT,'min_score':{'type':'number','minimum':0},'min_confidence':{'type':'number','minimum':0,'maximum':1},'tags':{'type':'array','minItems':1,'maxItems':100,'uniqueItems':True,'items':{**ID,'maxLength':256}},'keep_state':{'enum':['pending','keep','discard','featured']},'analysis_state':{'enum':['queued','processing','completed','low_confidence','skipped','failed']},'clarity_state':{'enum':['clear','average','blurred']},'recognition_state':{'enum':['recognized','needs_review','unknown']},'recommended_only':{'type':'boolean'},'group_id':ID,'scene_id':ID}
    normalized={k:nullable(v) if k not in ['tags','recommended_only'] else v for k,v in filter_props.items()}
    normalized['tags']={**filter_props['tags'],'minItems':0}
    query_props={**filter_props,'cursor':ID,'page_size':{'type':'integer','minimum':1,'maximum':60},'sort':{'enum':SORTS},'expected_project_version':UINT}
    photo_props={'file_id':ID,'filename':ID,'format':ID,'version':UINT,'thumb_ref':nullable({'type':'string'}),'preview_ref':nullable({'type':'string'}),'analysis_state':filter_props['analysis_state'],'is_recommended':{'type':'boolean'},'user_tags':{'type':'array','items':{'type':'string'}},'asset_id':nullable(ID),'captured_at':nullable({'type':'string','format':'date-time'}),'keep_state':nullable(filter_props['keep_state']),'recognition':nullable({'type':'object'}),'rating':nullable({'type':'object'})}
    stats_keys=['project_photo_count','no_bird_photo_count','single_bird_photo_count','multibird_photo_count','unknown_photo_count']
    defs={
      'CapabilitiesExtension':obj({'contract_version':{'const':VERSION},'classification_rule':{'const':RULE},'list_filter':{'type':'boolean'},'project_counts':{'type':'boolean'},'snapshot_pagination':{'const':True},'maximum_page_size':{'const':60}}),
      'CapabilitiesResponse':obj({'data':obj({'multibird_gallery':{'anyOf':[{'type':'null'},{'type':'object'}]}},required=[],extra=True)},required=['data'],extra=True),
      'Headers':obj({'X-Api-Version':{'const':'v1'},HEADER:{'const':VERSION}},extra=True),
      'ListQuery':obj(query_props,required=[]),
      'ListRequest':obj({'project_id':ID,'headers':ref('Headers'),'query':ref('ListQuery')}),
      'NormalizedFilter':obj(normalized),
      'PhotoRecord':obj(photo_props,required=['file_id','filename','format','version','thumb_ref','preview_ref','analysis_state','is_recommended','user_tags'],extra=True),
      'ProjectCounts':obj({'scope':{'const':'project_snapshot'},**{k:UINT for k in stats_keys}}),
      'GalleryMetadata':obj({'contract_version':{'const':VERSION},'classification_rule':{'const':RULE},'device_id':ID,'project_id':ID,'project_version':UINT,'applied_filter':ref('NormalizedFilter'),'sort':{'enum':SORTS},'page_size':{'type':'integer','minimum':1,'maximum':60},'project_counts':nullable(ref('ProjectCounts')),'matched_photo_count':nullable(UINT)}),
      'GalleryPageResponse':obj({'data':obj({'items':{'type':'array','maxItems':60,'items':ref('PhotoRecord')},'version':UINT,'has_more':{'type':'boolean'},'next_cursor':nullable(ID),'multibird_gallery':ref('GalleryMetadata')})}),
      'MembershipCase':obj({'summary':SUMMARY_REF,'expected_category':{'enum':['multi','single','no_bird','unknown']}}),
      'SourceRow':obj({'photo':ref('PhotoRecord'),'summary':SUMMARY_REF}),
      'Dataset':obj({'device_id':ID,'project_id':ID,'project_version':UINT,'rows':{'type':'array','items':ref('SourceRow')}}),
      'AvailabilityCase':obj({'capabilities':nullable(ref('CapabilitiesResponse')),'connected':{'type':'boolean'},'verified_cache':{'type':'boolean'},'error_status':nullable({'type':'integer','minimum':100,'maximum':599}),'expected_mode':{'enum':['server','scan','cache','unsupported','unavailable','reauth']}}),
      'CountPresentation':obj({'source':{'enum':['server','scan','cache','unsupported','unavailable']},'coverage':{'enum':['complete_project_snapshot','partial_scan','partial_cache','none']},'project_version':nullable(UINT),'project_multibird_photo_count':nullable(UINT),'filtered_photo_count':nullable(UINT),'observed_matching_photo_count':UINT,'show_project_count':{'type':'boolean'},'confirmed_empty':{'type':'boolean'}}),
      'CopySelectionProof':obj({'device_id':ID,'project_id':ID,'project_version':UINT,'manifest_revision':UINT,'selection_mode':{'enum':['all_filtered_photos','explicit_photos']},'coverage':{'enum':['complete_project_snapshot','partial']},'applied_filter':ref('NormalizedFilter'),'copy_scope':{'const':'selected_assets'},'legacy_filter':{'type':'null'},'source_photos':{'type':'array','minItems':1,'items':obj({'file_id':ID,'asset_id':ID,'photo_version':UINT})},'asset_ids':{'type':'array','minItems':1,'uniqueItems':True,'items':ID},'selected_photo_count':{'type':'integer','minimum':1,'maximum':MAX},'expected_unique_count':{'type':'integer','minimum':1,'maximum':MAX}}),
      'Error':obj({'error_code':{'enum':list(ERRORS)},'error_message':ID,'details':{'type':'object'}},required=['error_code','error_message']),
      'Transition':obj({'kind':{'enum':['reanalysis','subject_decision','photo_metadata']},'file_id':ID,'target_scope':{'enum':['none','primary','non_primary']},'query':ref('ListQuery'),'before':ref('Dataset'),'after':ref('Dataset'),'expected_before_ids':{'type':'array','uniqueItems':True,'items':ID},'expected_after_ids':{'type':'array','uniqueItems':True,'items':ID},'expected_before_counts':ref('ProjectCounts'),'expected_after_counts':ref('ProjectCounts'),'old_cursor_policy':{'const':'reject_old_cursor_then_restart'},'migrate_subject_draft_by_ordinal':{'const':False}}),
    }
    defs['PhotoRecord']['$comment']='Existing photo payload stays owned by its original protocol; version/file identity required by this opt-in extension. Existing additional photo fields remain allowed.'
    defs['ListRequest']['$comment']='Test representation of path/header/query; GET has no JSON request body.'
    schema={'$schema':'https://json-schema.org/draft/2020-12/schema','title':VERSION+' supplement 1','contract_version':VERSION,'$defs':defs}
    write(DEST/'multibird-gallery-v1.schema.json',schema)
    responses={str(status):{'description':code,'content':{'application/json':{'schema':{'$ref':'multibird-gallery-v1.schema.json#/$defs/Error'}}}} for code,status in ERRORS.items()}
    params=[{'name':'projectId','in':'path','required':True,'schema':ID},{'name':'X-Api-Version','in':'header','required':True,'schema':{'const':'v1'}},{'name':HEADER,'in':'header','required':True,'schema':{'const':VERSION}}]
    params += [{'name':k,'in':'query','required':False,'schema':v,**({'style':'form','explode':True} if k=='tags' else {})} for k,v in query_props.items()]
    api={'openapi':'3.1.0','info':{'title':'Multibird gallery additive App profile','version':'1.0.0-app.1','description':'App contract selected by user authorization. No runtime or real backend availability is claimed. Existing v1 calls without the opt-in header keep the frozen response.'},'security':[{'bearerAuth':[]}],'paths':{
      '/api/v1/recognition-capabilities':{'get':{'operationId':'R0-MG','parameters':[{'name':'X-Api-Version','in':'header','required':True,'schema':{'const':'v1'}}],'responses':{'200':{'description':'Add data.multibird_gallery independently of data.multibird','content':{'application/json':{'schema':{'$ref':'multibird-gallery-v1.schema.json#/$defs/CapabilitiesResponse'}}}},**{k:v for k,v in responses.items() if k in ['401','403','404','429','500','503']}}}},
      '/api/v1/projects/{projectId}/files':{'get':{'operationId':'G1','summary':'Opt-in versioned gallery list and project counts','parameters':params,'responses':{'200':{'description':'One complete page from a single project version','content':{'application/json':{'schema':{'$ref':'multibird-gallery-v1.schema.json#/$defs/GalleryPageResponse'}}}},**responses}}},
    },'components':{'securitySchemes':{'bearerAuth':{'type':'http','scheme':'bearer'}}}}
    write(DEST/'multibird-gallery-v1.openapi.json',api)

def summary(file, count=None, availability='ready', version=12, truncated=False, total=None, species='白鹭'):
    s=clone(old_cases['summary_page_mixed']['data']['items'][0])
    s.update(file_id=file,photo_version=version,availability=availability)
    if availability!='ready':
        for k in ['recognition_revision','snapshot_version','candidate_count','total_detected_count','truncated','primary_subject_id','primary_display_species']:s[k]=None
        if availability=='not_found':s['photo_version']=None
    else:
        s.update(candidate_count=count,total_detected_count=(total if truncated else count),truncated=truncated)
        s['primary_subject_id']=None if count==0 else 'primary-'+file
        s['primary_display_species']=None if count==0 else species
    return s
def row(file,count=None,availability='ready',state='pending',index=0,**kwargs):
    s=summary(file,count,availability,**kwargs)
    photo={'file_id':file,'asset_id':'asset-'+file,'filename':file+'.JPG','format':'JPEG','version':s['photo_version'],'thumb_ref':'https://synthetic.invalid/thumb/'+file,'preview_ref':'https://synthetic.invalid/preview/'+file,'analysis_state':'processing' if availability=='processing' else 'completed','is_recommended':index%2==0,'user_tags':['湿地'] if index%2==0 else [],'keep_state':state,'clarity_state':'clear','captured_at':f'2026-12-10T08:00:{index:02d}+08:00','group_id':'group-a','scene_id':'scene-a','rating':{'total_score':4.8-index*.2},'recognition':None if availability!='ready' or count==0 else {'species_topn':[{'species_id':'species-egret','name':s['primary_display_species'],'confidence':.95-index*.05}],'low_confidence':index==1,'verdict':'medium' if index==1 else 'high','top1_class':'species-egret'}}
    return {'photo':photo,'summary':s}
DATA={'device_id':'test-box-a','project_id':'test-project','project_version':50,'rows':[
  row('multi-same',2,state='keep',index=0),row('multi-filtered',3,index=1,species='林鹬'),row('multi-truncated',1,state='featured',index=2,truncated=True),row('multi-other',4,state='discard',index=3,species='夜鹭'),row('single',1,state='keep',index=4),row('zero',0,state='discard',index=5),row('waiting',availability='processing',index=6),row('legacy',availability='legacy',index=7),
]}
DATA['rows'][4]['photo']['user_tags']=['多鸟']
def category(s):
    if s['availability']!='ready':return 'unknown'
    return 'multi' if s['candidate_count']>=2 or s['truncated'] else 'no_bird' if s['candidate_count']==0 else 'single'
def counts(ds):
    cats=[category(r['summary']) for r in ds['rows']]
    return {'scope':'project_snapshot','project_photo_count':len(cats),'no_bird_photo_count':cats.count('no_bird'),'single_bird_photo_count':cats.count('single'),'multibird_photo_count':cats.count('multi'),'unknown_photo_count':cats.count('unknown')}
def matched(ds,q):
    result=[]
    for r in ds['rows']:
        p,s=r['photo'],r['summary'];recogn=p.get('recognition') or {};cand=recogn.get('species_topn',[])
        if q.get('bird_count_min') and category(s)!='multi':continue
        if q.get('keep_state') and (p['keep_state'] not in ['keep','featured'] if q['keep_state']=='keep' else p['keep_state']!=q['keep_state']):continue
        if q.get('recognition_state')=='needs_review' and not (p['analysis_state'] in ['completed','low_confidence'] and (not cand or recogn.get('low_confidence') or recogn.get('verdict') in ['medium','unknown'])):continue
        if q.get('recognition_state')=='recognized' and not (p['analysis_state'] in ['completed','low_confidence'] and cand and not recogn.get('low_confidence') and recogn.get('verdict','high')=='high'):continue
        if q.get('recognition_state')=='unknown' and not (p['analysis_state'] in ['completed','low_confidence'] and (recogn.get('verdict')=='unknown' or not cand)):continue
        if q.get('analysis_state') and p['analysis_state']!=q['analysis_state']:continue
        if q.get('clarity_state') and p['clarity_state']!=q['clarity_state']:continue
        if q.get('tags') and not set(q['tags'])<=set(p['user_tags']):continue
        if q.get('min_score') is not None and p.get('rating',{}).get('total_score',-1)<q['min_score']:continue
        if q.get('min_confidence') is not None and (cand[0]['confidence'] if cand else -1)<q['min_confidence']:continue
        if q.get('recommended_only') and not p['is_recommended']:continue
        if any(q.get(k) and p.get(k)!=q[k] for k in ['group_id','scene_id']):continue
        species=[p.get('user_species','')]+[str(c.get(k,'')) for c in cand for k in ['name','species_id','english_name','latin_name']]
        if q.get('species') and not any(q['species'].lower() in v.lower() for v in species):continue
        if q.get('search') and not any(q['search'].lower() in v.lower() for v in [p['filename'],*p['user_tags'],*species]):continue
        result.append(r)
    sort=q.get('sort','captured_at_desc')
    def field(r):
        p=r['photo'];cs=(p.get('recognition') or {}).get('species_topn',[])
        if sort.startswith('score'):return p.get('rating',{}).get('total_score',-1)
        if sort.startswith('confidence'):return cs[0]['confidence'] if cs else -1
        if sort.startswith('filename'):return p['filename'].lower()
        if sort=='recommended_desc':return (p['is_recommended'],p.get('rating',{}).get('total_score',-1))
        return p.get('captured_at','')
    result.sort(key=lambda r:r['photo']['file_id'])
    result.sort(key=field,reverse=sort.endswith('_desc'))
    return result
def page_case(q=None,offset=0,capability=None,dataset=None):
    ds=clone(dataset or DATA);q=clone(q or {'bird_count_min':2,'page_size':2});size=q.get('page_size',60);rows=matched(ds,q)
    if offset:q.update(cursor='opaque-cursor-'+str(offset),expected_project_version=ds['project_version'])
    take=rows[offset:offset+size];caps=clone(capability or cap());supported=caps['data']['multibird_gallery']['project_counts']
    meta={'contract_version':VERSION,'classification_rule':RULE,'device_id':ds['device_id'],'project_id':ds['project_id'],'project_version':ds['project_version'],'applied_filter':normal(q),'sort':q.get('sort','captured_at_desc'),'page_size':size,'project_counts':counts(ds) if supported else None,'matched_photo_count':len(rows) if supported else None}
    value={'data':{'items':[clone(r['photo']) for r in take],'version':ds['project_version'],'has_more':offset+len(take)<len(rows),'next_cursor':'opaque-next-'+str(offset+len(take)) if offset+len(take)<len(rows) else None,'multibird_gallery':meta}}
    context={'request':request(q),'capabilities':caps,'dataset':ds,'seen_file_ids':[r['photo']['file_id'] for r in rows[:offset]]}
    if offset:context['cursor_origin']={'device_id':ds['device_id'],'project_id':ds['project_id'],'project_version':ds['project_version'],'applied_filter':normal(q),'sort':q.get('sort','captured_at_desc'),'page_size':size}
    return value,context

def make_fixtures():
    cases=[];transitions=[]
    def add(id,schema,value,context=None,valid=True,error=None):
        c={'id':id,'schema':schema,'valid':valid,'value':clone(value),'context':clone(context or {})}
        if error:c['expected_error']=error
        cases.append(c);return c
    add('capabilities_full','CapabilitiesResponse',cap())
    add('capabilities_scan_only','CapabilitiesResponse',cap(False,False))
    add('capabilities_counts_only','CapabilitiesResponse',cap(False,True))
    add('capabilities_absent','CapabilitiesResponse',{'data':{'unrelated_feature':True}})
    add('capabilities_null','CapabilitiesResponse',{'data':{'multibird_gallery':None}})
    future=cap();future['data']['multibird_gallery']={'contract_version':'multibird-gallery-v9','new_field':True};add('capabilities_future','CapabilitiesResponse',future)
    for label,change in [('unknown_field',lambda v:v['data']['multibird_gallery'].update(extra=True)),('pagination_false',lambda v:v['data']['multibird_gallery'].update(snapshot_pagination=False)),('page_limit',lambda v:v['data']['multibird_gallery'].update(maximum_page_size=200)),('rule',lambda v:v['data']['multibird_gallery'].update(classification_rule='distinct-species-min2')),('missing_n3',lambda v:v['data']['multibird'].update(summaries=False))]:
        v=cap();change(v);add('reject_capabilities_'+label,'CapabilitiesResponse',v,valid=False,error='capability')
    samples=[('two_same_species',summary('two-egrets',2),'multi'),('filtered_targets',summary('small-and-blurred',3),'multi'),('classification_pending_but_detection_ready',summary('classifying',2,species=None),'multi'),('truncated_one_known_total',summary('truncated-one',1,truncated=True,total=4),'multi'),('truncated_one_unknown_total',summary('truncated-one-unknown',1,truncated=True),'multi'),('truncated_sixteen',summary('limit',16,truncated=True,total=20),'multi'),('one',summary('one',1),'single'),('zero',summary('none',0),'no_bird')]
    for availability in ['pending','processing','failed','legacy','not_found']:samples.append((availability,summary(availability,availability=availability),'unknown'))
    for name,s,c in samples:add('membership_'+name,'MembershipCase',{'summary':s,'expected_category':c})
    bad=summary('bad',2);add('reject_distinct_species_rule','MembershipCase',{'summary':bad,'expected_category':'single'},valid=False,error='membership')
    for name,change in [('fake_pending_zero',lambda v:v.update(availability='pending')),('unknown_total_without_truncation',lambda v:v.update(total_detected_count=None)),('count_total_mismatch',lambda v:v.update(total_detected_count=3)),('missing_version',lambda v:v.update(photo_version=None)),('not_found_metadata',lambda v:v.update(availability='not_found'))]:
        s=summary('bad',2);change(s);add('reject_membership_'+name,'MembershipCase',{'summary':s,'expected_category':'multi'},valid=False,error='summary')
    for name,q in [('multi',{'bird_count_min':2}),('all',{}),('multi_keep_includes_featured',{'bird_count_min':2,'keep_state':'keep'}),('multi_pending_review',{'bird_count_min':2,'recognition_state':'needs_review'}),('multi_primary_species',{'bird_count_min':2,'species':'夜鹭'}),('multi_search',{'bird_count_min':2,'search':'湿地'}),('multi_score',{'bird_count_min':2,'min_score':4.3}),('multi_confidence',{'bird_count_min':2,'min_confidence':.9}),('multi_tags',{'bird_count_min':2,'tags':['湿地']}),('multi_recommended',{'bird_count_min':2,'recommended_only':True}),('multi_group_scene',{'bird_count_min':2,'group_id':'group-a','scene_id':'scene-a'}),('empty_complete',{'bird_count_min':2,'species':'不存在的鸟种'})]:
        v,c=page_case({**q,'page_size':60});add('page_'+name,'GalleryPageResponse',v,c)
    for sort in SORTS:
        v,c=page_case({'bird_count_min':2,'sort':sort,'page_size':60});add('sort_'+sort,'GalleryPageResponse',v,c)
    for offset in [0,2]:
        v,c=page_case(offset=offset);add('page_'+('first' if offset==0 else 'continuation'),'GalleryPageResponse',v,c)
    v,c=page_case({'bird_count_min':2,'page_size':60},capability=cap(True,False));add('page_counts_not_supported','GalleryPageResponse',v,c)
    v,c=page_case({'page_size':60},capability=cap(False,True));add('page_counts_only_profile','GalleryPageResponse',v,c)
    v,c=page_case({'bird_count_min':2,'page_size':60});v['data']['items'][0]['future_photo_field']={'kept_by_original_protocol':True};add('page_original_photo_fields_remain_open','GalleryPageResponse',v,c)
    good_request=request({'bird_count_min':2,'page_size':60});add('request_first','ListRequest',good_request,{'capabilities':cap()})
    q=request({'bird_count_min':2,'cursor':'opaque','expected_project_version':50});add('request_continuation','ListRequest',q,{'capabilities':cap()})
    for name,modify in [('min_one',lambda r:r['query'].update(bird_count_min=1)),('page_61',lambda r:r['query'].update(page_size=61)),('unknown_query',lambda r:r['query'].update(any_bird_species='白鹭')),('missing_header',lambda r:r['headers'].pop(HEADER)),('future_header',lambda r:r['headers'].update({HEADER:'multibird-gallery-v2'})),('cursor_without_version',lambda r:r['query'].update(cursor='opaque')),('negative_version',lambda r:r['query'].update(expected_project_version=-1)),('fractional_count',lambda r:r['query'].update(bird_count_min=2.5)),('unsafe_version',lambda r:r['query'].update(expected_project_version=MAX+1)),('duplicate_tags',lambda r:r['query'].update(tags=['湿地','湿地']))]:
        r=clone(good_request);modify(r);add('reject_request_'+name,'ListRequest',r,{'capabilities':cap()},False,'schema' if name!='cursor_without_version' else 'cursor')
    add('reject_request_unadvertised_filter','ListRequest',good_request,{'capabilities':cap(False,False)},False,'capability')
    for name,modify in [('duplicate_file',lambda v,c:v['data']['items'].__setitem__(1,clone(v['data']['items'][0]))),('wrong_device',lambda v,c:v['data']['multibird_gallery'].update(device_id='other')),('wrong_project',lambda v,c:v['data']['multibird_gallery'].update(project_id='other')),('wrong_project_version',lambda v,c:v['data']['multibird_gallery'].update(project_version=51)),('stale_photo_version',lambda v,c:v['data']['items'][0].update(version=1)),('sum_counts',lambda v,c:v['data']['multibird_gallery']['project_counts'].update(multibird_photo_count=5)),('bird_total_as_photo_count',lambda v,c:v['data']['multibird_gallery']['project_counts'].update(project_photo_count=30)),('missing_count',lambda v,c:v['data']['multibird_gallery']['project_counts'].pop('unknown_photo_count')),('wrong_filter_echo',lambda v,c:v['data']['multibird_gallery']['applied_filter'].update(bird_count_min=None)),('no_cursor_with_more',lambda v,c:v['data'].update(next_cursor=None)),('empty_with_more',lambda v,c:v['data'].update(items=[])),('cursor_without_more',lambda v,c:v['data'].update(has_more=False)),('scope_of_count',lambda v,c:v['data']['multibird_gallery']['project_counts'].update(scope='current_page')),('extra_metadata',lambda v,c:v['data']['multibird_gallery'].update(total_birds=99)),('skip_next_rows',lambda v,c:v['data']['items'].reverse()),('single_with_manual_multi_tag',lambda v,c:v['data']['items'].__setitem__(0,clone(DATA['rows'][4]['photo']))),('unknown_is_not_multi',lambda v,c:v['data']['items'].__setitem__(0,clone(DATA['rows'][6]['photo']))),('wrong_matched_total',lambda v,c:v['data']['multibird_gallery'].update(matched_photo_count=1))]:
        v,c=page_case();modify(v,c);add('reject_page_'+name,'GalleryPageResponse',v,c,False,'schema' if name in ['missing_count','scope_of_count','extra_metadata'] else 'page')
    v,c=page_case(offset=2);v['data']['items'][0]=clone(DATA['rows'][3]['photo']);add('reject_page_repeated_from_previous_page','GalleryPageResponse',v,c,False,'page')
    for name,field,val in [('cursor_project','project_id','other'),('cursor_version','project_version',49),('cursor_sort','sort','score_desc'),('cursor_filter','applied_filter',normal({'bird_count_min':2,'keep_state':'keep'}))]:
        v,c=page_case(offset=2);c['cursor_origin'][field]=val;add('reject_'+name,'GalleryPageResponse',v,c,False,'cursor')
    for name,connected,verified,error,r0,expected in [('server',True,False,None,cap(),'server'),('no_verified_capability',True,False,None,None,'unavailable'),('scan_only',True,False,None,cap(False,False),'scan'),('no_extension_but_n3',True,False,None,old_cases['capabilities_supported'],'scan'),('legacy',True,False,None,{'data':{}},'unsupported'),('future_gallery_with_n3',True,False,None,future,'scan'),('offline_cache',False,True,None,cap(),'cache'),('offline_no_cache',False,False,None,None,'unavailable'),('transport_cache',True,True,503,None,'cache'),('transport_no_cache',True,False,503,None,'unavailable'),('unauthorized',True,True,401,None,'reauth'),('forbidden',False,True,403,None,'reauth'),('r0_missing',True,True,404,None,'unsupported')]:
        add('availability_'+name,'AvailabilityCase',{'capabilities':r0,'connected':connected,'verified_cache':verified,'error_status':error,'expected_mode':expected})
    for mode,coverage in [('cache','partial_cache'),('scan','partial_scan'),('unsupported','none'),('unavailable','none')]:
        p={'source':mode,'coverage':coverage,'project_version':50 if mode in ['cache','scan'] else None,'project_multibird_photo_count':None,'filtered_photo_count':None,'observed_matching_photo_count':2 if mode in ['cache','scan'] else 0,'show_project_count':False,'confirmed_empty':False}
        add('presentation_'+mode,'CountPresentation',p)
        for field,value in [('show_project_count',True),('filtered_photo_count',0),('confirmed_empty',True)]:
            bad=clone(p);bad[field]=value;add('reject_presentation_'+mode+'_'+field,'CountPresentation',bad,valid=False,error='presentation')
    p={'source':'scan','coverage':'complete_project_snapshot','project_version':50,'project_multibird_photo_count':4,'filtered_photo_count':4,'observed_matching_photo_count':4,'show_project_count':True,'confirmed_empty':False};add('presentation_complete_scan','CountPresentation',p,{'scan_complete':True,'snapshot_version_consistent':True})
    add('reject_presentation_unproven_complete_scan','CountPresentation',p,valid=False,error='presentation')
    p.update(source='server',project_multibird_photo_count=4,filtered_photo_count=0,observed_matching_photo_count=0,confirmed_empty=True);add('presentation_confirmed_empty','CountPresentation',p,{'page_is_initial':True,'has_more':False,'matched_photo_count':0})
    add('reject_presentation_empty_from_partial_page','CountPresentation',p,{'page_is_initial':False,'has_more':True,'matched_photo_count':4},False,'presentation')
    def copy_proof(rows,mode='all_filtered_photos',coverage='complete_project_snapshot'):
        photos=[{'file_id':r['photo']['file_id'],'asset_id':r['photo']['asset_id'],'photo_version':r['photo']['version']} for r in rows]
        assets=list(dict.fromkeys(p['asset_id'] for p in photos))
        return {'device_id':DATA['device_id'],'project_id':DATA['project_id'],'project_version':50,'manifest_revision':7,'selection_mode':mode,'coverage':coverage,'applied_filter':normal({'bird_count_min':2}),'copy_scope':'selected_assets','legacy_filter':None,'source_photos':photos,'asset_ids':assets,'selected_photo_count':len(photos),'expected_unique_count':len(assets)}
    rows=matched(DATA,{'bird_count_min':2});cp=copy_proof(rows);ctx={'dataset':DATA,'manifest_assets':{r['photo']['file_id']:r['photo']['asset_id'] for r in DATA['rows']}}
    add('copy_all_filtered_snapshot','CopySelectionProof',cp,ctx)
    add('copy_explicit_partial_selection','CopySelectionProof',copy_proof(rows[:1],'explicit_photos','partial'),ctx)
    raw_pair=copy_proof(rows[:2],'explicit_photos');raw_pair['source_photos'][1]['asset_id']=raw_pair['source_photos'][0]['asset_id'];raw_pair['asset_ids']=raw_pair['asset_ids'][:1];raw_pair['expected_unique_count']=1;pairctx=clone(ctx);pairctx['manifest_assets'][raw_pair['source_photos'][1]['file_id']]=raw_pair['asset_ids'][0];add('copy_raw_jpeg_same_asset','CopySelectionProof',raw_pair,pairctx)
    for name,modify in [('partial_all',lambda p:p.update(coverage='partial')),('visible_page_only',lambda p:p.update(source_photos=p['source_photos'][:1],asset_ids=p['asset_ids'][:1],selected_photo_count=1,expected_unique_count=1)),('duplicate_asset_ids',lambda p:p['asset_ids'].append(p['asset_ids'][0])),('bird_count_as_photo_count',lambda p:p.update(selected_photo_count=16)),('wrong_manifest_asset',lambda p:p['source_photos'][0].update(asset_id='subject-id')),('dropped_multi_filter',lambda p:p['applied_filter'].update(bird_count_min=None)),('legacy_filter_unknown_field',lambda p:p.update(legacy_filter={'filter_schema_version':'gallery-filter-v1','bird_count_min':2})),('wrong_scope',lambda p:p.update(copy_scope='filtered_assets')),('stale_version',lambda p:p['source_photos'][0].update(photo_version=1)),('wrong_project',lambda p:p.update(project_id='other'))]:
        v=clone(cp);modify(v);add('reject_copy_'+name,'CopySelectionProof',v,ctx,False,'schema' if name in ['duplicate_asset_ids','legacy_filter_unknown_field','wrong_scope'] else 'copy')
    for code,status in ERRORS.items():
        e={'error_code':code,'error_message':'合成错误样例'}
        if code=='PROJECT_SNAPSHOT_CHANGED':e['details']={'current_project_version':51}
        add('error_'+code.lower(),'Error',e,{'http_status':status})
    add('reject_error_status','Error',{'error_code':'PROJECT_SNAPSHOT_CHANGED','error_message':'changed'},{'http_status':200},False,'error')
    for name,file,newrow,kind,target,q in [
        ('multi_to_single','multi-same',row('multi-same',1,state='keep',index=0,version=13), 'reanalysis','none',{'bird_count_min':2}),
        ('single_to_multi','single',row('single',2,state='keep',index=4,version=13),'reanalysis','none',{'bird_count_min':2}),
        ('multi_to_processing','multi-filtered',row('multi-filtered',availability='processing',index=1,version=13),'reanalysis','none',{'bird_count_min':2}),
        ('non_primary_edit','multi-same',row('multi-same',2,state='keep',index=0,version=13),'subject_decision','non_primary',{'bird_count_min':2}),
        ('primary_edit_species_filter','multi-same',row('multi-same',2,state='keep',index=0,version=13),'subject_decision','primary',{'bird_count_min':2,'species':'夜鹭'}),
    ]:
        before=clone(DATA);after=clone(DATA);after['project_version']=51
        if kind=='reanalysis' and newrow['summary']['recognition_revision'] is not None:newrow['summary']['recognition_revision']='new-recognition-run'
        if kind=='subject_decision':newrow['summary']['snapshot_version']+=1
        if target=='primary':newrow['summary']['primary_display_species']='夜鹭';newrow['photo']['user_species']='夜鹭'
        for i,r in enumerate(after['rows']):
            if r['photo']['file_id']==file:after['rows'][i]=clone(newrow)
        t={'id':name,'schema':'Transition','valid':True,'value':{'kind':kind,'file_id':file,'target_scope':target,'query':q,'before':before,'after':after,'expected_before_ids':[r['photo']['file_id'] for r in matched(before,q)],'expected_after_ids':[r['photo']['file_id'] for r in matched(after,q)],'expected_before_counts':counts(before),'expected_after_counts':counts(after),'old_cursor_policy':'reject_old_cursor_then_restart','migrate_subject_draft_by_ordinal':False},'context':{}}
        transitions.append(t)
    for name,modify in [('revision_reused',lambda v:v['after']['rows'][0]['summary'].update(recognition_revision=v['before']['rows'][0]['summary']['recognition_revision'])),('counts_not_refreshed',lambda v:v.update(expected_after_counts=clone(v['expected_before_counts']))),('ordinal_migration',lambda v:v.update(migrate_subject_draft_by_ordinal=True)),('project_version_reused',lambda v:v['after'].update(project_version=50))]:
        t=clone(transitions[0]);t.update(id='reject_'+name,valid=False,expected_error='schema' if name=='ordinal_migration' else 'transition');modify(t['value']);transitions.append(t)
    fixture={'schema_version':1,'contract_version':VERSION,'implementation_profile':VERSION+'@app-20261210.1','data_origin':'illustrative_contract_test_data_not_real_model_output','cases':cases,'transitions':transitions}
    write(TEST/'fixtures.json',fixture)
    write(TEST/'fixture-manifest.json',{'schema_version':1,'contract_version':VERSION,'required_cases':[c['id'] for c in cases],'required_transitions':[t['id'] for t in transitions],'error_http_status':ERRORS,'scope':'Rules and test protocol only; no production HTTP calls or UI wiring'})
    write(DEST/'implementation-profile.json',{'schema_version':1,'batch':'多鸟分类补充1','profile':VERSION+'@app-20261210.1','wire_contract_version':VERSION,'classification_rule':RULE,'app_contract_selection':'confirmed_under_user_authorized_app_design','backend_joint_signoff_required_to_develop_app':False,'app_runtime_changed':False,'home_category_button_implemented':False,'backend_http_verified':False,'device_deployment_verified':False,'root_capability_field':'data.multibird_gallery','opt_in_header':{HEADER:VERSION},'existing_list_operation':'GET /api/v1/projects/{projectId}/files','request_filter':'bird_count_min=2','old_multibird_contract_unchanged':'multibird-v1@app-20261209.1','copy_strategy':'immutable selected_assets snapshot; do not extend gallery-filter-v1 silently','next_batch':'多鸟分类补充2：首页全链路'})
    write(DEST/'compatibility-matrix.json',{'schema_version':1,'rules':[
      {'id':'legacy_without_n3','behavior':'入口可见，解释当前盒子暂不支持；不显示假零或假空结果'},
      {'id':'n3_without_new_gallery','behavior':'逐页全项目扫描 + 每批最多60张N3，固定项目版本，未完成显示进度；只筛可见页不成立'},
      {'id':'server_filter','behavior':'能力协商和显式头启用服务端全项目筛选；每页绑定项目版本、完整筛选及排序'},
      {'id':'offline','behavior':'只显示匹配设备/项目/照片版本的缓存范围，不冒充当前项目总数'},
      {'id':'auth_failure','behavior':'401/403先恢复认证，不按离线缓存继续查询受限数据'},
      {'id':'future_or_missing_extension','behavior':'新扩展独立协商；已有N3可继续扫描，旧文件接口与R0.multibird严格对象保持原状'},
      {'id':'counts_unavailable','behavior':'统计子能力关闭时返回null，索引未就绪用503；不得使用0表示缺失'},
      {'id':'copy','behavior':'全筛选复制须完成一致枚举，显式选择可用已核对的子集；原复制API只接收固定唯一资产集合'},
      {'id':'reanalysis','behavior':'项目版本变化拒绝旧游标、重新查询与统计；新revision不按编号迁移草稿'},
      {'id':'species_and_tags','behavior':'同种两只算多鸟；手动多鸟标签不产生分类；鸟种搜索沿用原主鸟投影，非任意对象搜索'},
    ]})
    print(json.dumps({'cases':len(cases),'positive':sum(c['valid'] for c in cases),'negative':sum(not c['valid'] for c in cases),'transitions':len(transitions)},ensure_ascii=False))

if __name__=='__main__':
    make_schemas();make_fixtures()

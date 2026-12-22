WITH prm AS (
    SELECT CAST(? AS DATE)     AS beg_dt,
           CAST(? AS DATE) + 1 AS end_dt
    FROM   dual
),
atype AS (
    SELECT MAX(CASE WHEN cv.cdf_meaning = 'FIN NBR' THEN cv.code_value END) AS fin_cd,
           MAX(CASE WHEN cv.cdf_meaning = 'MRN'     THEN cv.code_value END) AS mrn_cd
    FROM   code_value cv
    WHERE  cv.code_set    = 319
    AND    cv.active_ind  = 1
    AND    cv.cdf_meaning IN ('FIN NBR', 'MRN')
),
tnf_cat AS (
    SELECT cv.code_value
    FROM   code_value cv
    WHERE  cv.code_set    = 200
    AND    cv.active_ind  = 1
    AND    cv.display_key IN ('TNFMEDICATION', 'TNFINTERMITTENT',
                              'TNFCONTINUOUS', 'PATIENTSOWNMED')
),
cand AS (
    SELECT DISTINCT e.person_id
    FROM   orm_ord_hist_snapshot s
    JOIN   encounter e ON e.encntr_id = s.encntr_id
    CROSS JOIN prm
    WHERE  s.performed_dt_tm >= prm.beg_dt
    AND    s.performed_dt_tm <  prm.end_dt
),
ranked AS (
    SELECT s.orm_ord_hist_snapshot_id,
           s.encntr_id,
           s.performed_dt_tm,
           s.performed_person_id,
           e.person_id,
           ROW_NUMBER() OVER (PARTITION BY e.person_id
                              ORDER BY s.performed_dt_tm DESC,
                                       s.orm_ord_hist_snapshot_id DESC) AS rn
    FROM   orm_ord_hist_snapshot s
    JOIN   encounter e ON e.encntr_id = s.encntr_id
    JOIN   cand c      ON c.person_id = e.person_id
)
SELECT p.name_full_formatted        AS patient_name,
       mrn.alias                    AS mrn,
       fin.alias                    AS fin,
       r.performed_dt_tm            AS medhx_documented_dt_tm,
       doc.name_full_formatted      AS medhx_documented_by,
       comp.order_mnemonic          AS tnf_type,
       comp.ordered_as_mnemonic     AS tnf_entered_as,
       comp.clinical_display_line   AS sig,
       e.reg_dt_tm                  AS admit_dt_tm,
       e.disch_dt_tm                AS disch_dt_tm,
       ostat.display                AS order_status
FROM   ranked r
CROSS JOIN prm
CROSS JOIN atype
JOIN   orm_ord_hist_snapshot_comp comp
       ON  comp.snapshot_id = r.orm_ord_hist_snapshot_id
JOIN   tnf_cat t
       ON  t.code_value = comp.catalog_cd
JOIN   encounter e
       ON  e.encntr_id = r.encntr_id
JOIN   person p
       ON  p.person_id = r.person_id
LEFT JOIN prsnl doc
       ON  doc.person_id = r.performed_person_id
LEFT JOIN encntr_alias fin
       ON  fin.encntr_id = e.encntr_id
       AND fin.active_ind = 1
       AND fin.end_effective_dt_tm > SYSDATE
       AND fin.encntr_alias_type_cd = atype.fin_cd
LEFT JOIN encntr_alias mrn
       ON  mrn.encntr_id = e.encntr_id
       AND mrn.active_ind = 1
       AND mrn.end_effective_dt_tm > SYSDATE
       AND mrn.encntr_alias_type_cd = atype.mrn_cd
LEFT JOIN code_value ostat ON ostat.code_value = comp.order_status_cd
WHERE  r.rn = 1
AND    r.performed_dt_tm >= prm.beg_dt
AND    r.performed_dt_tm <  prm.end_dt
ORDER BY r.performed_dt_tm DESC, p.name_full_formatted, comp.ordered_as_mnemonic

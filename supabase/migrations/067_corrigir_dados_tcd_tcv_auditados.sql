-- Corrige células pontuais divergentes encontradas na auditoria das tabelas
-- TCD/TCV. Não altera ordens, certificados, movimentações ou estoques.

update public.tcd_alcool t
set densid_vinte = v.densid_vinte
from (values
  (15::numeric, 818::numeric, 813.8::numeric),
  (20, 796, 796.0),
  (22, 784.5, 786.2),
  (24, 795, 798.4),
  (25, 785, 789.2),
  (26, 787, 792.0)
) as v(temperatura_obs, densid_obs, densid_vinte)
where t.temperatura_obs = v.temperatura_obs
  and t.densid_obs = v.densid_obs;

update public.tcd_petroleo t
set densid_vinte = v.densid_vinte
from (values
  (20.5::numeric, 830::numeric, 830.3::numeric),
  (20.5, 832, 832.3), (20.5, 833, 833.3), (20.5, 834, 834.3),
  (20.5, 835, 835.3), (20.5, 836, 836.3), (20.5, 837, 837.3),
  (20.5, 838, 838.3), (20.5, 839, 839.3),
  (24, 716, 719.3), (24, 717, 720.3), (24, 718, 721.3), (24, 719, 722.3),
  (24.5, 827, 830.0), (24.5, 828, 831.0), (24.5, 829, 832.0),
  (25, 706, 710.2), (25, 707, 711.2), (25, 708, 712.2), (25, 709, 713.2),
  (26, 861, 864.9), (26, 862, 865.9), (26, 863, 866.9), (26, 864, 867.9),
  (26, 865, 868.9), (26, 866, 869.9), (26, 867, 870.9), (26, 868, 871.9),
  (28.5, 810, 815.8),
  (28.5, 861, 866.5), (28.5, 862, 867.5), (28.5, 863, 868.5),
  (30.5, 771, 778.7), (30.5, 812, 819.2),
  (33, 740, 750.2),
  (34.5, 734, 745.5), (34.5, 735, 746.5), (34.5, 736, 747.5),
  (34.5, 852, 861.4), (34.5, 853, 862.4), (34.5, 854, 863.4),
  (34.5, 855, 864.4), (34.5, 856, 865.4),
  (38, 723, 737.5)
) as v(temperatura_obs, densid_obs, densid_vinte)
where t.temperatura_obs = v.temperatura_obs
  and t.densid_obs = v.densid_obs;

update public.tcv_petroleo t
set fcv = v.fcv
from (values
  (22.5::numeric, 776::numeric, 0.9976::numeric), (22.5, 777, 0.9976),
  (25.5, 846, 0.9956), (25.5, 847, 0.9956),
  (26.5, 722, 0.9924), (26.5, 723, 0.9924),
  (29.5, 808, 0.9916), (29.5, 809, 0.9916),
  (33.5, 844, 0.9891), (33.5, 845, 0.9891),
  (34, 850, 0.9888), (34, 851, 0.9888),
  (36, 712, 0.9807),
  (37.5, 728, 0.9799), (37.5, 729, 0.9799),
  (38, 724, 0.9791), (38, 725, 0.9791)
) as v(temperatura_obs, densid_vinte, fcv)
where t.temperatura_obs = v.temperatura_obs
  and t.densid_vinte = v.densid_vinte;

do $$
declare
  v_ok bigint;
begin
  select count(*) into v_ok
  from public.tcd_alcool t
  join (values
    (15::numeric,818::numeric,813.8::numeric), (20,796,796.0),
    (22,784.5,786.2), (24,795,798.4), (25,785,789.2), (26,787,792.0)
  ) v(temp, dens, valor)
    on t.temperatura_obs = v.temp and t.densid_obs = v.dens and t.densid_vinte = v.valor;
  if v_ok <> 6 then raise exception 'Correção TCD álcool incompleta: %/6.', v_ok; end if;

  select count(*) into v_ok
  from public.tcd_petroleo t
  join (values
    (20.5::numeric,830::numeric,830.3::numeric),
    (20.5,832,832.3),(20.5,833,833.3),(20.5,834,834.3),(20.5,835,835.3),
    (20.5,836,836.3),(20.5,837,837.3),(20.5,838,838.3),(20.5,839,839.3),
    (24,716,719.3),(24,717,720.3),(24,718,721.3),(24,719,722.3),
    (24.5,827,830.0),(24.5,828,831.0),(24.5,829,832.0),
    (25,706,710.2),(25,707,711.2),(25,708,712.2),(25,709,713.2),
    (26,861,864.9),(26,862,865.9),(26,863,866.9),(26,864,867.9),
    (26,865,868.9),(26,866,869.9),(26,867,870.9),(26,868,871.9),
    (28.5,810,815.8),(28.5,861,866.5),(28.5,862,867.5),(28.5,863,868.5),
    (30.5,771,778.7),(30.5,812,819.2),(33,740,750.2),
    (34.5,734,745.5),(34.5,735,746.5),(34.5,736,747.5),
    (34.5,852,861.4),(34.5,853,862.4),(34.5,854,863.4),
    (34.5,855,864.4),(34.5,856,865.4),(38,723,737.5)
  ) v(temp, dens, valor)
    on t.temperatura_obs = v.temp and t.densid_obs = v.dens and t.densid_vinte = v.valor;
  if v_ok <> 44 then raise exception 'Correção TCD petróleo incompleta: %/44.', v_ok; end if;

  select count(*) into v_ok
  from public.tcv_petroleo t
  join (values
    (22.5::numeric,776::numeric,0.9976::numeric),(22.5,777,0.9976),
    (25.5,846,0.9956),(25.5,847,0.9956),(26.5,722,0.9924),(26.5,723,0.9924),
    (29.5,808,0.9916),(29.5,809,0.9916),(33.5,844,0.9891),(33.5,845,0.9891),
    (34,850,0.9888),(34,851,0.9888),(36,712,0.9807),
    (37.5,728,0.9799),(37.5,729,0.9799),(38,724,0.9791),(38,725,0.9791)
  ) v(temp, dens, valor)
    on t.temperatura_obs = v.temp and t.densid_vinte = v.dens and t.fcv = v.valor;
  if v_ok <> 17 then raise exception 'Correção TCV petróleo incompleta: %/17.', v_ok; end if;
end;
$$;

notify pgrst, 'reload schema';

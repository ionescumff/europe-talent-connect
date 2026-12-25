-- Assigned-record access requires a current staff role
DROP POLICY IF EXISTS "View candidates" ON public.cv_submissions;
CREATE POLICY "View candidates" ON public.cv_submissions
  FOR SELECT TO authenticated
  USING (
    (select public.is_internal((select auth.uid())))
    OR (assigned_to = (select auth.uid()) AND (select public.is_staff((select auth.uid()))))
  );

DROP POLICY IF EXISTS "View enquiries" ON public.vacancy_enquiries;
CREATE POLICY "View enquiries" ON public.vacancy_enquiries
  FOR SELECT TO authenticated
  USING (
    (select public.is_internal((select auth.uid())))
    OR (assigned_to = (select auth.uid()) AND (select public.is_staff((select auth.uid()))))
  );

CREATE OR REPLACE FUNCTION public.can_view_candidate(_user_id uuid, _candidate uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.is_internal(_user_id)
    or (public.is_staff(_user_id)
        and exists (select 1 from public.cv_submissions where id = _candidate and assigned_to = _user_id))
$function$;

DROP POLICY IF EXISTS "Staff read CV files" ON storage.objects;
CREATE POLICY "Staff read CV files" ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'cvs'
    AND EXISTS (
      SELECT 1 FROM public.cv_submissions c
      WHERE c.cv_path = objects.name
        AND (
          public.is_internal((select auth.uid()))
          OR (c.assigned_to = (select auth.uid()) AND public.is_staff((select auth.uid())))
        )
    )
  );

-- Records can only be assigned to people who currently hold a staff role
CREATE OR REPLACE FUNCTION public.validate_lead_assignee()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.assigned_to is not null
     and (tg_op = 'INSERT' or new.assigned_to is distinct from old.assigned_to)
     and not public.is_staff(new.assigned_to) then
    raise exception 'Records can only be assigned to current staff members'
      using errcode = '42501';
  end if;
  return new;
end $function$;

REVOKE EXECUTE ON FUNCTION public.validate_lead_assignee() FROM public, anon, authenticated;

DROP TRIGGER IF EXISTS validate_cv_submission_assignee ON public.cv_submissions;
CREATE TRIGGER validate_cv_submission_assignee
  BEFORE INSERT OR UPDATE OF assigned_to ON public.cv_submissions
  FOR EACH ROW EXECUTE FUNCTION public.validate_lead_assignee();

DROP TRIGGER IF EXISTS validate_vacancy_enquiry_assignee ON public.vacancy_enquiries;
CREATE TRIGGER validate_vacancy_enquiry_assignee
  BEFORE INSERT OR UPDATE OF assigned_to ON public.vacancy_enquiries
  FOR EACH ROW EXECUTE FUNCTION public.validate_lead_assignee();
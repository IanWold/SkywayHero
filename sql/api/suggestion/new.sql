-- GET /suggest?place=<slug> (or building=<slug>, building=<slug>&to_building=<slug>
-- for a skyway, review=<id>)  Tell the admins what's wrong. Needs an account.

create or replace function api.suggestion_new(
    place text default '',
    building text default '',
    to_building text default '',
    review text default ''
)
returns api."text/html"
language plpgsql stable as $$
declare
    t record;
    heading text;
begin
    t := internal.suggestion_target(place, building, to_building, review);
    
    if t.kind is null then
        return internal.not_found(
            what =>
                case
                    when place <> '' then 'place'
                    when to_building <> '' then 'skyway'
                    when building <> '' then 'building'
                    else 'review'
                end
        );
    end if;

    heading := case when t.kind = 'review' then 'Report a review' else 'Suggest an edit' end;
    
    if internal.uid() is null then
        return internal.page(
            title => heading,
            body => internal.login_prompt(
                what => lower(heading),
                next => internal.suggest_href(
                    place => nullif(place, ''),
                    building => nullif(building, ''),
                    to_building => nullif(to_building, ''),
                    review => nullif(review, '')::bigint
                )
            )
        );
    end if;

    return internal.page(
        title => heading,
        body => internal.tpl(
            template => $html$
<div class="row"><div class="col-6 offset-3" id="suggest">
    <h1>{{heading}}</h1>
    <div class="mb-4">{{{about}}}</div>
    <form hx-post="/rpc/suggestion_save" hx-target="#suggest-msg" class="card" autocomplete="off">
        <input type="hidden" name="place" value="{{place}}">
        <input type="hidden" name="building" value="{{building}}">
        <input type="hidden" name="to_building" value="{{to_building}}">
        <input type="hidden" name="review" value="{{review}}">
        {{{choices}}}
        <label data-field>{{note_label}} <small class="text-light">(optional)</small>
            <textarea name="note" rows="3" maxlength="1000"></textarea></label>
        <div id="suggest-msg"></div>
        <p class="hstack"><button type="submit">Send to the admins</button> <a class="button ghost" href="{{back_href}}">Cancel</a></p>
    </form>
</div></div>$html$,

            vals => jsonb_build_object(
                'heading', heading,
                'about', internal.suggestion_about(t.business_id, t.building_id, t.to_building_id, t.review_id),
                'place', place,
                'building', building,
                'to_building', to_building,
                'review', review,
                'choices', internal.suggestion_choices(t.kind, t.skyway_closed_until is not null),
                'note_label', case when t.kind = 'review' then 'What''s wrong with it?' else 'Anything to add?' end,
                'back_href', t.back_href
            )
        )
    );
end $$;

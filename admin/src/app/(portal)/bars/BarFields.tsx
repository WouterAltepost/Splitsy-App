import { PinPicker } from "@/components/PinPicker";

export interface BarValues {
  name: string;
  address: string | null;
  lat: number;
  lng: number;
  country: string | null;
  opening_hours: string | null;
  serves_food: boolean | null;
  has_live_music: boolean | null;
  has_terrace?: boolean | null;
  shows_football?: boolean | null;
  stout_confidence?: string | null;
  osm_ref?: string | null;
}

function triValue(v: boolean | null | undefined) {
  return v === true ? "yes" : v === false ? "no" : "";
}

function Tri({ name, label, value }: { name: string; label: string; value: boolean | null | undefined }) {
  return (
    <label className="block">
      <span className="label">{label}</span>
      <select name={name} defaultValue={triValue(value)} className="field">
        <option value="">Don&apos;t know</option>
        <option value="yes">Yes</option>
        <option value="no">No</option>
      </select>
    </label>
  );
}

/** The bar's fields, shared by the editor and "Add a bar". */
export function BarFields({ values, withExtras = true }: { values: BarValues; withExtras?: boolean }) {
  return (
    <div className="grid gap-4 lg:grid-cols-2">
      <div className="space-y-4">
        <label className="block">
          <span className="label">Name</span>
          <input name="name" required maxLength={120} defaultValue={values.name} className="field" />
        </label>
        <label className="block">
          <span className="label">Address</span>
          <input name="address" maxLength={300} defaultValue={values.address ?? ""} className="field" placeholder="Street 1, City" />
        </label>
        <div className="grid grid-cols-[6rem_1fr] gap-3">
          <label className="block">
            <span className="label">Country</span>
            <input name="country" maxLength={2} defaultValue={values.country ?? ""} className="field uppercase" placeholder="NL" />
          </label>
          <label className="block">
            <span className="label">Opening hours</span>
            <input
              name="opening_hours"
              maxLength={300}
              defaultValue={values.opening_hours ?? ""}
              className="field"
              placeholder="Mo-Th 16:00-01:00; Fr-Sa 12:00-03:00"
            />
          </label>
        </div>
        <div className="grid grid-cols-2 gap-3">
          <Tri name="serves_food" label="Serves food" value={values.serves_food} />
          <Tri name="has_live_music" label="Live music" value={values.has_live_music} />
          {withExtras ? (
            <>
              <Tri name="has_terrace" label="Terrace" value={values.has_terrace} />
              <Tri name="shows_football" label="Football" value={values.shows_football} />
            </>
          ) : null}
        </div>
        <label className="block">
          <span className="label">Stout</span>
          <select name={withExtras ? "stout" : "pours_stout"} defaultValue={values.stout_confidence ?? (withExtras ? "" : "yes")} className="field">
            <option value="yes">Confirmed pours stout</option>
            <option value="likely">Likely pours stout</option>
            {withExtras ? <option value="">Unknown</option> : null}
          </select>
        </label>
      </div>
      <div>
        <span className="label">Pin</span>
        <PinPicker lat={values.lat} lng={values.lng} editable height={320} />
      </div>
    </div>
  );
}

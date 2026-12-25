import { InstallCommand } from "./InstallCommand";
import { REPO } from "./links";
import css from "./Sections.module.css";

export function Cost() {
  return (
    <section className={`${css.section} ${css.cost}`}>
      <figure aria-label="A tiny weight for Vitals beside the huge weight of the stuck build, drawn to the same scale">
        <div className={css.speck}>
          <span className={css.rope} />
          <img src="/iron.webp" alt="" loading="lazy" />
          <span>Vitals, 1%</span>
        </div>
        <div className={css.giant}>
          <span className={css.rope} />
          <img src="/weight.webp" alt="" loading="lazy" />
        </div>
      </figure>
      <div className={css.prose}>
        <h2>Vitals itself takes about 1% of one core.</h2>
        <p>
          Measured on an M4 with the menu closed. Temperature, power and GPU are read only while something shows them.
        </p>
      </div>
    </section>
  );
}

export function Install() {
  return (
    <section id="install" className={`${css.section} ${css.lit} ${css.install}`}>
      <div className={css.steps}>
        <div>
          <h2>Install Vitals</h2>
          <p>There is no download yet, so your Mac builds it from source. You need Apple&rsquo;s Command Line Tools for macOS&nbsp;27. Xcode is not needed.</p>
          <InstallCommand />
        </div>
        <dl className={css.facts}>
          <div>
            <dt>Runs on</dt>
            <dd>macOS 13 or later, on Apple Silicon. Intel Macs are not supported.</dd>
          </div>
          <div>
            <dt>Asks for</dt>
            <dd>No password and no admin rights. So it can only see and stop your own processes.</dd>
          </div>
          <div>
            <dt>Sends</dt>
            <dd>Nothing. Everything is read on your Mac, and there is no telemetry.</dd>
          </div>
          <div>
            <dt>To remove it</dt>
            <dd>Quit Vitals, delete it from Applications, and run <code>defaults delete dev.zop.vitals</code>.</dd>
          </div>
        </dl>
      </div>
      <div className={css.ground}>
        <img className={css.floor} src="/floor.webp" width={2400} height={860} loading="lazy"
          alt="The weights from the top of the page, lying on the floor" />
        <footer className={css.footer}>
          <span>Vitals 1.0</span>
          <a href={REPO}>Source on GitHub</a>
          <a href={`${REPO}/issues/new`}>Report a problem</a>
          <a href="#top">Back to the top</a>
        </footer>
      </div>
    </section>
  );
}

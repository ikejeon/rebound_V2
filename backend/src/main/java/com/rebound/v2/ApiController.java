package com.rebound.v2;

import static com.rebound.v2.Contracts.*;

import io.micrometer.core.instrument.MeterRegistry;
import jakarta.validation.Valid;
import java.util.*;
import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1")
public class ApiController {
  private final CatalogStore store;
  private final AssessmentService assessments;
  private final MeterRegistry metrics;
  private final AiService ai;

  public ApiController(
      CatalogStore store, AssessmentService assessments, MeterRegistry metrics, AiService ai) {
    this.store = store;
    this.assessments = assessments;
    this.metrics = metrics;
    this.ai = ai;
  }

  @GetMapping("/products/lookup")
  public Map<String, Object> lookup(
      @RequestParam String barcode, @RequestParam(defaultValue = "US") String market) {
    if (!market.equals("US")) throw new IllegalArgumentException("Current catalog market is US");
    String canonical = Barcode.normalize(barcode);
    var candidates = store.lookup(canonical, market);
    metrics.counter("rebound.lookups", "result", candidates.isEmpty() ? "miss" : "hit").increment();
    return Map.of("barcode", canonical, "candidates", candidates, "requiresConfirmation", true);
  }

  @GetMapping("/products")
  public List<Formula> products() {
    return store.browse();
  }

  @GetMapping("/ingredients")
  public List<String> ingredients(@RequestParam String query) {
    return store.dictionary(store.currentModel().normalizationVersion()).suggest(query);
  }

  /** Whether photos can be read here, so that the app does not send one in vain. */
  @GetMapping("/labels/read")
  public Map<String, Boolean> readsLabels() {
    return Map.of("available", ai.readsLabels());
  }

  @PostMapping(value = "/labels/read", consumes = MediaType.IMAGE_JPEG_VALUE)
  public AiContracts.LabelReading readLabel(
      @RequestBody byte[] photo,
      @RequestAttribute(name = RequestGuard.BETA_TOKEN_ATTRIBUTE, required = false) UUID token) {
    return ai.readLabel(photo, token);
  }

  @PostMapping("/formulas/resolve")
  public FormulaSnapshot resolve(@Valid @RequestBody ResolveRequest request) {
    return assessments.resolve(request);
  }

  @PostMapping("/assessments")
  public Assessment assess(@Valid @RequestBody AssessmentRequest request) {
    return assessments.assess(request);
  }

  @PostMapping("/formulas/identify")
  public AiContracts.IdentityResult identify(
      @Valid @RequestBody ResolveRequest request,
      @RequestAttribute(name = RequestGuard.BETA_TOKEN_ATTRIBUTE, required = false) UUID token) {
    return ai.identify(request, token);
  }

  @PostMapping("/assessments/explanation")
  public AiContracts.Explanation explain(
      @Valid @RequestBody AiContracts.ExplanationRequest request,
      @RequestAttribute(name = RequestGuard.BETA_TOKEN_ATTRIBUTE, required = false) UUID token) {
    return ai.explain(request, token);
  }

  @GetMapping("/evidence/{id}")
  public Evidence evidence(@PathVariable String id) {
    return store.evidence(id);
  }

  @GetMapping("/assessment-models/current")
  public Model model() {
    return store.currentModel();
  }
}
